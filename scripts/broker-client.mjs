// Broker client for container workers. Sends one typed JSON request
// over the per-run Unix socket and prints the JSON response.
// Usage: broker-client.mjs <socket> <json-request>
import net from "node:net";
import { readFileSync } from "node:fs";

const [socket, request] = process.argv.slice(2);
if (!socket || !request) {
  console.error("Usage: broker-client.mjs <socket> <json-request>");
  process.exit(2);
}

const client = net.createConnection({ path: socket }, () => {
  client.write(request + "\n");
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
