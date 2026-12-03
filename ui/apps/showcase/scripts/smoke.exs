for {path, expected} <- [
  {"/sessions/sf-144", "Repair workspace cleanup"},
  {"/sessions/sf-142/output?channel=stderr&event_id=evt-003", "refresh_session"},
  {"/storybook/examples/session_workspace", "Assertion failed"},
  {"/storybook/execution/session_list", "Document worker lifecycle"},
  {"/storybook/developer_tools/output_controls", "stdout"},
  {"/assets/storybook.css", "@scope (.liveforge-story)"}
] do
  {body, 0} = System.cmd("curl", ["--noproxy", "*", "-fsS", "http://127.0.0.1:4000" <> path])
  true = body =~ expected
  IO.puts("HTTP 200: #{path}: PASS")
end
