// Broker client for container workers. Sends one typed JSON request
// over TCP on the internal container network and prints the JSON
// response. The per-run token comes from FACTORY_BROKER_TOKEN and is
// never printed. Usage: broker-client.mjs <json-request>
import net from "node:net";

const [request] = process.argv.slice(2);
const host = process.env.FACTORY_BROKER_HOST;
const port = Number(process.env.FACTORY_BROKER_PORT);
const token = process.env.FACTORY_BROKER_TOKEN;
if (!request || !host || !port || !token) {
  console.error(
    "Set FACTORY_BROKER_HOST, FACTORY_BROKER_PORT and FACTORY_BROKER_TOKEN, then pass a JSON request.",
  );
  process.exit(2);
}

const payload = JSON.stringify({ ...JSON.parse(request), token });
const client = net.createConnection({ host, port }, () => {
  client.write(payload + "\n");
});
let buffer = "";
client.setEncoding("utf8");
client.on("data", (chunk) => {
  buffer += chunk;
  const line = buffer.split("\n")[0];
  if (line) {
    console.log(line);
    client.end();
  }
});
client.on("error", (error) => {
  console.error(`Broker request failed: ${error.message}`);
  process.exit(1);
});
