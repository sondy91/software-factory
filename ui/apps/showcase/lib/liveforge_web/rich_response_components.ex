defmodule LiveforgeWeb.RichResponseComponents do
  @moduledoc "Escaped, bounded response content."
  use Phoenix.Component
  import LiveforgeWeb.ReviewComponents, only: [code_block: 1]

  attr(:id, :string, required: true)
  attr(:text, :string, default: "")
  attr(:status, :string, default: "complete")
  attr(:format, :string, default: "markdown")

  def rich_response(assigns) do
    assigns = assign(assigns, :parsed, Liveforge.RichResponse.parse(assigns.text, assigns.format))

    ~H"""
    <div id={@id} class="rich-response" data-status={@status}>
      <p :if={@parsed.text == ""} class="rich-response-empty muted">No response content yet.</p>
      <.rich_node :for={node <- @parsed.blocks} node={node} prefix={@id} />
      <p :if={@parsed.truncated} class="rich-response-notice">Preview limited to 16,384 bytes.</p>
      <p :if={@parsed.error} class="rich-response-notice">{@parsed.error}</p>
    </div>
    """
  end

  attr(:node, :map, required: true)
  attr(:prefix, :string, required: true)

  defp rich_node(assigns) do
    ~H"""
    <p :if={@node.type == :paragraph}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></p>
    <h3 :if={@node.type == :heading3}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></h3>
    <h4 :if={@node.type == :heading4}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></h4>
    <strong :if={@node.type == :strong}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></strong>
    <em :if={@node.type == :em}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></em>
    <blockquote :if={@node.type == :quote}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></blockquote>
    <ul :if={@node.type == :unordered}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></ul>
    <ol :if={@node.type == :ordered} start={@node.start}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></ol>
    <li :if={@node.type == :item}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></li>
    <a :if={@node.type == :link} href={@node.href}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></a>
    <span :if={@node.type == :inert}><.rich_node :for={child <- @node.children} node={child} prefix={@prefix}/></span>
    <span :if={@node.type == :text}>{@node.text}</span>
    <pre :if={@node.type == :plain} class="rich-response-plain">{"\n" <> @node.text}</pre>
    <code :if={@node.type == :code}>{@node.text}</code>
    <br :if={@node.type == :break}/><hr :if={@node.type == :rule}/>
    <.code_block :if={@node.type == :code_block} id={"#{@prefix}-code-#{@node.index}"} code={@node.text} language={@node.language} line_numbers={false} />
    """
  end
end
