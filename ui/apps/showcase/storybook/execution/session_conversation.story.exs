defmodule Liveforge.Stories.SessionConversation do
  use PhoenixStorybook.Story, :component
  alias PhoenixStorybook.Stories.Variation
  def function, do: &LiveforgeWeb.ObservationComponents.session_conversation/1
  def render_source, do: :function
  def layout, do: :one_column

  def variations do
    base = %{session_id: "session-1", run_id: "run-1", attempt_id: "attempt-1"}

    messages = [
      Map.merge(base, %{
        id: "event-1",
        seq: 1,
        role: "operator",
        time: "09:42",
        text: "Review the workspace and suggest the next step."
      }),
      Map.merge(base, %{
        id: "event-2",
        seq: 2,
        role: "agent",
        time: "09:43",
        text: "I will inspect the existing files and report the findings."
      })
    ]

    long =
      Map.merge(base, %{
        id: "event-3",
        seq: 3,
        role: "agent",
        time: "09:44",
        text:
          String.duplicate("The local fixture contains a review note about the workspace. ", 30)
      })

    [
      %Variation{
        id: :default,
        attributes: %{id: "conversation-default", messages: messages, selected_id: "event-2"}
      },
      %Variation{id: :empty, attributes: %{id: "conversation-empty", messages: []}},
      %Variation{id: :long, attributes: %{id: "conversation-long", messages: messages ++ [long]}}
    ]
  end
end
