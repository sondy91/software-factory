#!/usr/bin/env node
// Prototype Pi RPC adapter. The caller must supply isolation and lifecycle control.
import { spawn } from "node:child_process";
import { pathToFileURL } from "node:url";

const LIMIT = 1024 * 1024;

export function runPi(child, prompt, timeoutMs = 90000, signal) {
  if (typeof prompt !== "string" || !prompt.trim() || Buffer.byteLength(prompt) > 16384)
    throw new Error("invalid bounded prompt");
  return new Promise((resolve, reject) => {
    let buffer = Buffer.alloc(0),
      total = 0,
      sessionId,
      accepted = false,
      finalMessage;
    const events = [];
    let finished = false;
    let completionError;
    const timer = setTimeout(() => finish(new Error("Pi attempt deadline exceeded")), timeoutMs);
    const cancel = () => {
      const error = new Error("Pi attempt cancelled");
      if (finished) completionError = error;
      else finish(error);
    };
    function finish(error, result) {
      if (finished) return;
      finished = true;
      completionError = error;
      clearTimeout(timer);
      let settled = false;
      let killTimer;
      let uncertainTimer;
      function settle(stopError) {
        if (settled) return;
        settled = true;
        clearTimeout(killTimer);
        clearTimeout(uncertainTimer);
        signal?.removeEventListener("abort", cancel);
        if (stopError || completionError) reject(stopError || completionError);
        else resolve(result);
      }
      if (!child.pid || child.exitCode !== null || child.signalCode !== null) return settle();
      child.once("exit", () => settle());
      child.kill("SIGTERM");
      killTimer = setTimeout(() => child.kill("SIGKILL"), 2000);
      uncertainTimer = setTimeout(() => settle(new Error("Pi termination is uncertain")), 5000);
    }
    function send(message) {
      child.stdin.write(JSON.stringify(message) + "\n");
    }
    child.on("error", () => finish(new Error("Pi failed to launch")));
    child.on("exit", () => finish(new Error("Pi exited before the attempt settled")));
    child.stdout.on("data", (chunk) => {
      if (finished) return;
      total += chunk.length;
      if (total > LIMIT) return finish(new Error("Pi event limit exceeded"));
      buffer = Buffer.concat([buffer, chunk]);
      for (let index; (index = buffer.indexOf(10)) !== -1;) {
        let line = buffer.subarray(0, index);
        buffer = buffer.subarray(index + 1);
        if (line.at(-1) === 13) line = line.subarray(0, -1);
        let event;
        try {
          event = JSON.parse(line.toString("utf8"));
        } catch {
          return finish(new Error("invalid Pi RPC event"));
        }
        if (!event || typeof event !== "object" || Array.isArray(event))
          return finish(new Error("invalid Pi RPC event"));
        if (event.type === "response" && event.id === "factory-state") {
          if (sessionId) return finish(new Error("duplicate Pi session response"));
          if (
            !event.success ||
            typeof event.data?.sessionId !== "string" ||
            !event.data.sessionId ||
            event.data.sessionId.length > 200
          )
            return finish(new Error("Pi session unavailable"));
          sessionId = event.data.sessionId;
          send({ id: "factory-prompt", type: "prompt", message: prompt });
        } else if (event.type === "response" && event.id === "factory-prompt") {
          if (!sessionId || accepted) return finish(new Error("unexpected Pi prompt response"));
          if (!event.success || event.data?.disposition !== "started")
            return finish(new Error("Pi prompt was not started"));
          accepted = true;
        } else if (event.type !== "response") {
          events.push(event);
          if (event.type === "message_end" && event.message?.role === "assistant")
            finalMessage = event.message;
          if (event.type === "agent_settled") {
            if (
              !sessionId ||
              !accepted ||
              event.aborted !== false ||
              finalMessage?.stopReason !== "stop"
            )
              return finish(new Error("Pi attempt did not complete successfully"));
            const finalText = Array.isArray(finalMessage.content)
              ? finalMessage.content
                  .filter((item) => item?.type === "text" && typeof item.text === "string")
                  .map((item) => item.text)
                  .join("\n")
              : "";
            if (!finalText.trim() || Buffer.byteLength(finalText) > 16384)
              return finish(new Error("Pi final response is missing or oversized"));
            return finish(null, {
              harness: "pi",
              provider: "ollama",
              sessionId,
              finalText,
              events,
            });
          }
        }
      }
    });
    child.stdin.on("error", () => finish(new Error("Pi command channel failed")));
    if (signal?.aborted) return cancel();
    signal?.addEventListener("abort", cancel, { once: true });
    send({ id: "factory-state", type: "get_state" });
  });
}

async function main() {
  const model = process.env.MODEL || "";
  if (!/^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,199}$/.test(model)) throw new Error("invalid local model");
  let prompt = "";
  process.stdin.setEncoding("utf8");
  for await (const chunk of process.stdin) {
    prompt += chunk;
    if (Buffer.byteLength(prompt) > 16384) throw new Error("invalid bounded prompt");
  }
  const child = spawn(
    "node",
    [
      "/opt/pi/dist/bundle/cli.js",
      "--provider",
      "ollama",
      "--model",
      model,
      "--mode",
      "rpc",
      "--no-session",
      "--no-extensions",
      "--no-skills",
      "--no-prompt-templates",
      "--no-context-files",
      "--no-mcp",
      "--tools",
      "read,write",
    ],
    { stdio: ["pipe", "pipe", "ignore"] },
  );
  const controller = new AbortController();
  const cancel = () => controller.abort();
  process.once("SIGTERM", cancel);
  process.once("SIGINT", cancel);
  try {
    const result = await runPi(child, prompt, 90000, controller.signal);
    process.stdout.write(
      JSON.stringify({ ...result, model, authMode: "local-none", resume: false }) + "\n",
    );
  } finally {
    process.removeListener("SIGTERM", cancel);
    process.removeListener("SIGINT", cancel);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(() => {
    process.stderr.write("Pi attempt failed; reconcile before retrying\n");
    process.exitCode = 1;
  });
}
