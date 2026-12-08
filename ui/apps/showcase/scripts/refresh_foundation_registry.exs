path = "registry/components.json"
registry = Jason.decode!(File.read!(path))

entries =
  Enum.map(registry["components"], fn entry ->
    if entry["layer"] == "primitive" do
      mod = Module.concat([entry["module"]])
      Code.ensure_loaded!(mod)
      function = String.to_existing_atom(entry["function"])
      meta = mod.__components__()[function]

      entry
      |> Map.put("attributes", Enum.map(meta.attrs, &to_string(&1.name)))
      |> Map.put("slots", Enum.map(meta.slots, &to_string(&1.name)))
      |> Map.put(
        "source_sha256",
        :crypto.hash(:sha256, File.read!(entry["source"])) |> Base.encode16(case: :lower)
      )
    else
      entry
      |> Map.put(
        "source_sha256",
        :crypto.hash(:sha256, File.read!(entry["source"])) |> Base.encode16(case: :lower)
      )
    end
  end)

File.write!(path, Jason.encode!(Map.put(registry, "components", entries), pretty: true) <> "\n")
IO.puts("Refreshed exported attributes/slots and source hashes from compiled component metadata.")
