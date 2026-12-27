import test from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { runPi } from "./pi_rpc_adapter.mjs";

function fake(body) {
  return spawn(
    process.execPath,
    [
      "-e",
      `
    let buffer = '';
    process.stdin.on('data', chunk => {
      buffer += chunk;
      let n;
      while ((n = buffer.indexOf('\\n')) >= 0) {
        const request = JSON.parse(buffer.slice(0, n)); buffer = buffer.slice(n + 1);
        ${body}
      }
    });
    function emit(v) { process.stdout.write(JSON.stringify(v) + '\\n'); }
  `,
    ],
    { stdio: ["pipe", "pipe", "ignore"] },
  );
}
const state = `if(request.type==='get_state') emit({type:'response',id:request.id,success:true,data:{sessionId:'native-session'}});`;

test("preserves native events and waits for settlement", async () => {
  const child = fake(`${state}
    if(request.type==='prompt') {
      emit({type:'response',id:request.id,success:true,data:{disposition:'started'}});
      emit({type:'message_end',message:{role:'assistant',stopReason:'stop',content:[{type:'text',text:'done'}]}});
      emit({type:'agent_end'}); emit({type:'agent_settled',aborted:false});
    }`);
  const result = await runPi(child, "synthetic prompt", 2000);
  assert.equal(result.sessionId, "native-session");
  assert.equal(result.events.at(-1).type, "agent_settled");
});

test("rejects provider errors, aborted attempts and missing sessions", async () => {
  for (const finish of [
    `emit({type:'message_end',message:{role:'assistant',stopReason:'error'}}); emit({type:'agent_settled',aborted:false});`,
    `emit({type:'message_end',message:{role:'assistant',stopReason:'stop'}}); emit({type:'agent_settled',aborted:true});`,
  ]) {
    const child = fake(
      `${state} if(request.type==='prompt'){emit({type:'response',id:request.id,success:true,data:{disposition:'started'}});${finish}}`,
    );
    await assert.rejects(runPi(child, "synthetic prompt", 2000), /did not complete/);
  }
  const child = fake(
    `if(request.type==='get_state') emit({type:'response',id:request.id,success:true,data:{}});`,
  );
  await assert.rejects(runPi(child, "synthetic prompt", 2000), /session unavailable/);
});

test("rejects oversized streams and times out stalled attempts", async () => {
  const oversized = fake(
    `if(request.type==='get_state') process.stdout.write('x'.repeat(1048577));`,
  );
  await assert.rejects(runPi(oversized, "synthetic prompt", 2000), /event limit/);
  const stalled = fake("");
  await assert.rejects(runPi(stalled, "synthetic prompt", 100), /deadline/);
});

test("cancellation fails the attempt instead of accepting a later result", async () => {
  const child = fake(state);
  const controller = new AbortController();
  const attempt = runPi(child, "synthetic prompt", 2000, controller.signal);
  controller.abort();
  await assert.rejects(attempt, /cancelled/);
  assert.ok(child.exitCode !== null || child.signalCode !== null);
});

test("successful completion waits for the Pi process to exit", async () => {
  const child = fake(`
    if(request.type==='get_state') process.on('SIGTERM',()=>setTimeout(()=>process.exit(0),150));
    ${state}
    if(request.type==='prompt') {
      emit({type:'response',id:request.id,success:true,data:{disposition:'started'}});
      emit({type:'message_end',message:{role:'assistant',stopReason:'stop',content:[{type:'text',text:'done'}]}});
      emit({type:'agent_settled',aborted:false});
    }`);
  await runPi(child, "synthetic prompt", 2000);
  assert.equal(child.exitCode, 0);
});

test("duplicate session responses cannot start another prompt", async () => {
  const child = fake(`if(request.type==='get_state') {
    const response={type:'response',id:request.id,success:true,data:{sessionId:'native-session'}};
    emit(response); emit(response);
  }`);
  await assert.rejects(runPi(child, "synthetic prompt", 2000), /duplicate Pi session/);
  assert.ok(child.exitCode !== null || child.signalCode !== null);
});

test("cancellation during shutdown overrides a settled response", async () => {
  const child = fake(`
    if(request.type==='get_state') process.on('SIGTERM',()=>setTimeout(()=>process.exit(0),150));
    ${state}
    if(request.type==='prompt') {
      emit({type:'response',id:request.id,success:true,data:{disposition:'started'}});
      emit({type:'message_end',message:{role:'assistant',stopReason:'stop',content:[{type:'text',text:'done'}]}});
      emit({type:'agent_settled',aborted:false});
    }`);
  const controller = new AbortController();
  const attempt = runPi(child, "synthetic prompt", 2000, controller.signal);
  let observed = "";
  child.stdout.on("data", (data) => {
    observed += data.toString();
    if (observed.includes("agent_settled")) controller.abort();
  });
  await assert.rejects(attempt, /cancelled/);
  assert.equal(child.exitCode, 0);
});
