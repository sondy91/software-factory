for {path, expected} <- [{"/sessions/sf-142", "explorer-source"}, {"/gallery/code_block?variant=json", "run.json"}, {"/storybook/developer_tools/trace", "Worker execution"}, {"/storybook/developer_tools/diff_viewer", "lib/auth/token.ex"}] do
  {body, 0} = System.cmd("curl", ["--noproxy", "*", "-fsS", "http://127.0.0.1:4000" <> path])
  true = body =~ expected
  IO.puts("HTTP 200: #{path}: PASS")
end
