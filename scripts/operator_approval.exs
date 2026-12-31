defmodule OperatorApproval do
  @moduledoc """
  Deny-by-default, HMAC-bound operator approval for one precise run and action.

  The operator/controller process holds the HMAC secret and this store. The
  worker never holds either: an approval is a signed capability, not a claim
  about the macOS user, and `begin/5` is the only way to consume one. Issuing
  requires distinct requester and approver principals; a shared OS user
  proves nothing and is not consulted. The caller must serialize `begin/5`,
  `complete/2` and `interrupt/2` in the controller process. Interrupting an
  in-flight execution parks the approval permanently: reconcile first, then
  obtain a fresh approval. No network, file, or credential access occurs here.
  """

  @actions [:dispatch, :publish, :retry, :defer]
  @max_ttl_seconds 300
  @keys [
    :action,
    :approver,
    :expires_at,
    :inputs_digest,
    :issued_at,
    :nonce,
    :requester,
    :run_id,
    :signature,
    :version
  ]

  def actions, do: @actions
  def max_ttl_seconds, do: @max_ttl_seconds

  def new_store, do: %{entries: %{}}

  def issue(store, secret, attrs, now, ttl \\ @max_ttl_seconds)

  def issue(store, secret, attrs, now, ttl)
      when is_map(store) and is_binary(secret) and is_map(attrs) and is_integer(now) do
    with :ok <- secret_ok?(secret),
         :ok <- ttl_ok?(ttl),
         {:ok, fields} <- validate_attrs(attrs),
         :ok <- distinct_principals?(fields),
         :ok <- nonce_free?(store, fields.nonce) do
      expires_at = now + ttl
      unsigned = Map.put(fields, :expires_at, expires_at) |> Map.put(:issued_at, now)
      approval = Map.put(unsigned, :signature, sign(secret, unsigned))
      {:ok, approval, put_entry(store, approval, :issued)}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def issue(_, _, _, _, _), do: {:error, :invalid_approval}

  def begin(store, secret, approval, context, now)
      when is_map(store) and is_binary(secret) and is_map(approval) and is_map(context) and
             is_integer(now) do
    with :ok <- shape_ok?(approval),
         :ok <- entry_ok?(store, approval),
         :ok <- signature_ok?(secret, approval),
         :ok <- not_expired?(approval, now),
         :ok <- context_ok?(approval, context) do
      {:ok, put_entry(store, approval, :executing)}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def begin(_, _, _, _, _), do: {:error, :denied}

  def complete(store, approval) when is_map(store) and is_map(approval) do
    transition(store, approval, :executing, :completed)
  end

  def complete(_, _), do: {:error, :denied}

  def interrupt(store, approval) when is_map(store) and is_map(approval) do
    transition(store, approval, :executing, :parked)
  end

  def interrupt(_, _), do: {:error, :denied}

  defp transition(store, approval, from, to) do
    with :ok <- shape_ok?(approval),
         {:ok, entry} <- Map.fetch(store.entries, approval.nonce),
         :ok <- digest_ok?(entry, approval),
         :ok <- if(entry.status == from, do: :ok, else: {:error, :not_executing}) do
      {:ok, put_entry(store, approval, to)}
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, :denied}
    end
  end

  defp put_entry(store, approval, status) do
    %{
      store
      | entries:
          Map.put(store.entries, approval.nonce, %{
            digest: approval_digest(approval),
            status: status
          })
    }
  end

  defp entry_ok?(store, approval) do
    case Map.fetch(store.entries, approval.nonce) do
      {:ok, %{status: :issued} = entry} ->
        digest_ok?(entry, approval)

      {:ok, %{status: :parked}} ->
        {:error, :parked}

      {:ok, _} ->
        {:error, :already_consumed}

      :error ->
        {:error, :unregistered}
    end
  end

  defp digest_ok?(%{digest: digest}, approval),
    do: if(digest == approval_digest(approval), do: :ok, else: {:error, :changed})

  defp validate_attrs(attrs) do
    with :ok <- require_keys(attrs, [:run_id, :action, :inputs, :requester, :approver, :nonce]),
         :ok <- if(text_ok?(attrs.run_id), do: :ok, else: {:error, :invalid_approval}),
         :ok <- if(text_ok?(attrs.requester), do: :ok, else: {:error, :invalid_approval}),
         :ok <- if(text_ok?(attrs.approver), do: :ok, else: {:error, :invalid_approval}),
         :ok <- if(text_ok?(attrs.nonce), do: :ok, else: {:error, :invalid_approval}),
         :ok <- if(attrs.action in @actions, do: :ok, else: {:error, :unknown_action}),
         {:ok, digest} <- inputs_digest(attrs.inputs) do
      {:ok,
       %{
         version: 1,
         run_id: attrs.run_id,
         action: attrs.action,
         inputs_digest: digest,
         requester: attrs.requester,
         approver: attrs.approver,
         nonce: attrs.nonce
       }}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp shape_ok?(approval) do
    if Enum.sort(Map.keys(approval)) == Enum.sort(@keys) and approval.version == 1 and
         approval.action in @actions and is_integer(approval.issued_at) and
         is_integer(approval.expires_at) and approval.expires_at > approval.issued_at and
         text_ok?(approval.run_id) and text_ok?(approval.requester) and
         text_ok?(approval.approver) and text_ok?(approval.nonce) and
         text_ok?(approval.inputs_digest) and text_ok?(approval.signature) and
         approval.requester != approval.approver do
      :ok
    else
      {:error, :invalid_approval}
    end
  end

  defp context_ok?(approval, context) do
    with :ok <- require_keys(context, [:run_id, :action, :inputs]),
         :ok <- if(context.run_id == approval.run_id, do: :ok, else: {:error, :changed_run}),
         :ok <- if(context.action == approval.action, do: :ok, else: {:error, :changed_action}),
         {:ok, digest} <- inputs_digest(context.inputs) do
      if digest == approval.inputs_digest, do: :ok, else: {:error, :changed_inputs}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp signature_ok?(secret, approval) do
    expected = sign(secret, Map.delete(approval, :signature))

    if byte_size(expected) == byte_size(approval.signature) and
         :crypto.hash_equals(expected, approval.signature),
       do: :ok,
       else: {:error, :bad_signature}
  end

  defp sign(secret, fields) do
    canonical =
      Enum.map_join(
        [
          "version",
          "run_id",
          "action",
          "inputs_digest",
          "requester",
          "approver",
          "issued_at",
          "expires_at",
          "nonce"
        ],
        "|",
        fn
          "version" -> Integer.to_string(fields.version)
          "run_id" -> fields.run_id
          "action" -> Atom.to_string(fields.action)
          "inputs_digest" -> fields.inputs_digest
          "requester" -> fields.requester
          "approver" -> fields.approver
          "issued_at" -> Integer.to_string(fields.issued_at)
          "expires_at" -> Integer.to_string(fields.expires_at)
          "nonce" -> fields.nonce
        end
      )

    :crypto.mac(:hmac, :sha256, secret, canonical) |> Base.encode16(case: :lower)
  end

  defp approval_digest(approval) do
    :crypto.hash(:sha256, :erlang.term_to_binary(Map.delete(approval, :signature)))
    |> Base.encode16(case: :lower)
  end

  defp inputs_digest(inputs) when is_map(inputs) do
    case canonical_encode(inputs) do
      {:ok, encoded} -> {:ok, :crypto.hash(:sha256, encoded) |> Base.encode16(case: :lower)}
      error -> error
    end
  end

  defp inputs_digest(_), do: {:error, :invalid_inputs}

  defp canonical_encode(map) when is_map(map) do
    keys = Map.keys(map)

    if Enum.all?(keys, &is_binary/1) do
      parts =
        Enum.sort(keys)
        |> Enum.reduce_while([], fn key, acc ->
          case canonical_encode(Map.fetch!(map, key)) do
            {:ok, value} -> {:cont, [{key, value} | acc]}
            error -> {:halt, error}
          end
        end)

      case parts do
        {:error, _} = error ->
          error

        _ ->
          {:ok,
           "{" <>
             (parts
              |> Enum.reverse()
              |> Enum.map_join(",", fn {key, value} -> inspect(key) <> ":" <> value end)) <> "}"}
      end
    else
      {:error, :invalid_inputs}
    end
  end

  defp canonical_encode(list) when is_list(list) do
    list
    |> Enum.reduce_while([], fn item, acc ->
      case canonical_encode(item) do
        {:ok, value} -> {:cont, [value | acc]}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:error, _} = error -> error
      parts -> {:ok, "[" <> (parts |> Enum.reverse() |> Enum.join(",")) <> "]"}
    end
  end

  defp canonical_encode(value) when is_binary(value), do: {:ok, inspect(value)}
  defp canonical_encode(value) when is_integer(value), do: {:ok, Integer.to_string(value)}
  defp canonical_encode(value) when is_boolean(value) or is_nil(value), do: {:ok, inspect(value)}
  defp canonical_encode(_), do: {:error, :invalid_inputs}

  defp require_keys(map, keys),
    do: if(Enum.all?(keys, &Map.has_key?(map, &1)), do: :ok, else: {:error, :invalid_approval})

  defp text_ok?(value),
    do:
      is_binary(value) and byte_size(value) in 1..256 and
        not String.contains?(value, ["\n", "\r", "\0"])

  defp secret_ok?(secret), do: if(byte_size(secret) >= 16, do: :ok, else: {:error, :weak_secret})

  defp ttl_ok?(ttl),
    do: if(is_integer(ttl) and ttl in 1..@max_ttl_seconds, do: :ok, else: {:error, :invalid_ttl})

  defp distinct_principals?(%{requester: requester, approver: approver}),
    do: if(requester != approver, do: :ok, else: {:error, :self_approval})

  defp nonce_free?(store, nonce),
    do: if(Map.has_key?(store.entries, nonce), do: {:error, :duplicate_nonce}, else: :ok)

  defp not_expired?(approval, now),
    do: if(now < approval.expires_at, do: :ok, else: {:error, :expired})
end
