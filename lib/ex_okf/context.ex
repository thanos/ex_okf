defmodule ExOKF.Context do
  @moduledoc """
  Provenance-aware AI context assembly.

  Walks the concept graph outward from a seed concept, ranks neighbors,
  respects a token budget, deduplicates content, and records a traversal
  explanation suitable for citations in agent prompts.

  Ranking and deeper provenance features continue to expand in v0.3.

  ## Fields (`t:t/0`)

  | Field | Type | Description |
  |-------|------|-------------|
  | `seed` | `String.t()` | Starting concept id, e.g. `"tables/orders"`. |
  | `chunks` | `[t:chunk/0]` | Ordered content chunks packed into the budget. |
  | `tokens_used` | `non_neg_integer()` | Approximate tokens consumed by `chunks`. |
  | `token_budget` | `pos_integer() \\| :infinity` | Budget passed to `build/3`. |
  | `traversal` | `[map()]` | Steps `%{concept_id, depth, score}` explaining ranking. |
  | `truncated` | `boolean()` | `true` when the budget stopped packing early. |

  ## Example

      %ExOKF.Context{
        seed: "tables/orders",
        chunks: [
          %{
            concept_id: "tables/orders",
            title: "Orders",
            type: "BigQuery Table",
            body: "# Schema\\n...",
            depth: 0,
            tokens: 120,
            citations: ["https://console.cloud.google.com/bigquery?..."]
          }
        ],
        tokens_used: 120,
        token_budget: 4000,
        traversal: [%{concept_id: "tables/orders", depth: 0, score: 1.0}],
        truncated: false
      }
  """

  alias ExOKF.{Bundle, Concept}

  @typedoc """
  A single packed context chunk.

  * `:concept_id` (`String.t()`) — source concept id
  * `:title` (`String.t()`) — display title
  * `:type` (`String.t() \\| nil`) — OKF type
  * `:body` (`String.t()`) — markdown body (may be truncated)
  * `:depth` (`non_neg_integer()`) — graph hops from the seed (`0` = seed)
  * `:tokens` (`non_neg_integer()`) — estimated token count for this chunk
  * `:citations` (`[String.t()]`) — resource URL plus external link targets
  """
  @type chunk :: %{
          concept_id: String.t(),
          title: String.t(),
          type: String.t() | nil,
          body: String.t(),
          depth: non_neg_integer(),
          tokens: non_neg_integer(),
          citations: [String.t()]
        }

  @typedoc """
  Assembled context result.

  See the module documentation for field meanings.
  """
  @type t :: %__MODULE__{
          seed: String.t(),
          chunks: [chunk()],
          tokens_used: non_neg_integer(),
          token_budget: pos_integer() | :infinity,
          traversal: [map()],
          truncated: boolean()
        }

  defstruct seed: nil,
            chunks: [],
            tokens_used: 0,
            token_budget: :infinity,
            traversal: [],
            truncated: false

  @typedoc """
  Options for `build/3`.

  * `{:depth, non_neg_integer()}` — max graph hops (default `2`)
  * `{:token_budget, pos_integer() | :infinity}` — approximate token limit
  * `{:include_seed, boolean()}` — include the seed concept (default `true`)
  * `{:chars_per_token, pos_integer()}` — heuristic divisor (default `4`)
  """
  @type option ::
          {:depth, non_neg_integer()}
          | {:token_budget, pos_integer() | :infinity}
          | {:include_seed, boolean()}
          | {:chars_per_token, pos_integer()}

  @doc """
  Assembles context around `concept_id`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle
    * `concept_id` (`String.t()`) — seed concept id
    * `opts` (`[t:option/0]`) — assembly options (see `t:option/0`)

  ## Returns

    * `{:ok, t()}` — assembled context
    * `{:error, {:unknown_concept, String.t()}}` — seed id not in the bundle

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> {:ok, ctx} = ExOKF.Context.build(bundle, "tables/orders", depth: 1, token_budget: 5000)
      iex> ctx.seed
      "tables/orders"
      iex> hd(ctx.chunks).concept_id
      "tables/orders"
  """
  @spec build(Bundle.t(), String.t(), [option()]) :: {:ok, t()} | {:error, term()}
  def build(%Bundle{} = bundle, concept_id, opts \\ []) do
    case Bundle.get_concept(bundle, concept_id) do
      nil ->
        {:error, {:unknown_concept, concept_id}}

      seed ->
        depth = Keyword.get(opts, :depth, 2)
        budget = Keyword.get(opts, :token_budget, :infinity)
        include_seed = Keyword.get(opts, :include_seed, true)
        chars_per_token = Keyword.get(opts, :chars_per_token, 4)

        ranked = rank_neighborhood(bundle, seed, depth, include_seed)
        {chunks, used, traversal, truncated} = pack(ranked, budget, chars_per_token)

        {:ok,
         %__MODULE__{
           seed: concept_id,
           chunks: chunks,
           tokens_used: used,
           token_budget: budget,
           traversal: traversal,
           truncated: truncated
         }}
    end
  end

  @doc """
  Renders assembled context as a single markdown prompt block.

  Includes per-chunk headings, optional citation lines, and a traversal
  appendix when steps were recorded.

  ## Parameters

    * `ctx` (`t:t/0`) — result of `build/3`

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> {:ok, ctx} = ExOKF.Context.build(bundle, "tables/orders", depth: 0)
      iex> prompt = ExOKF.Context.to_prompt(ctx)
      iex> prompt =~ "tables/orders"
      true
  """
  @spec to_prompt(t()) :: String.t()
  def to_prompt(%__MODULE__{} = ctx) do
    header = "# Context for `#{ctx.seed}`\n"

    body =
      Enum.map_join(ctx.chunks, "\n\n", fn chunk ->
        citations =
          case chunk.citations do
            [] -> ""
            list -> "\n\nCitations: " <> Enum.join(list, "; ")
          end

        """
        ## #{chunk.title} (`#{chunk.concept_id}`)
        Type: #{chunk.type || "unknown"} · depth #{chunk.depth}

        #{String.trim(chunk.body)}#{citations}
        """
        |> String.trim()
      end)

    explanation =
      case ctx.traversal do
        [] ->
          ""

        steps ->
          "\n\n---\nTraversal:\n" <>
            Enum.map_join(steps, "\n", fn step ->
              "- depth #{step.depth}: #{step.concept_id} (score #{Float.round(step.score * 1.0, 3)})"
            end)
      end

    header <> "\n" <> body <> explanation <> "\n"
  end

  defp rank_neighborhood(bundle, seed, max_depth, include_seed) do
    seed_entry = %{concept: seed, depth: 0, score: 1.0}

    neighbors =
      if max_depth < 1 do
        []
      else
        for d <- 1..max_depth,
            id <- ExOKF.Graph.reachable(bundle, seed.id, max_depth: d),
            concept = Bundle.get_concept(bundle, id),
            not is_nil(concept),
            uniq: true do
          backlink_boost = length(ExOKF.Graph.reverse_neighbors(bundle, id)) * 0.01
          score = 1.0 / d + backlink_boost
          %{concept: concept, depth: d, score: score}
        end
      end

    neighbors
    |> Enum.group_by(& &1.concept.id)
    |> Enum.map(fn {_id, group} ->
      Enum.max_by(group, fn e -> {e.score, -e.depth} end)
    end)
    |> Enum.sort_by(fn e -> {-e.score, e.depth, e.concept.id} end)
    |> then(fn rest ->
      if include_seed, do: [seed_entry | rest], else: rest
    end)
  end

  defp pack(entries, budget, chars_per_token) do
    Enum.reduce_while(entries, {[], 0, [], false}, fn entry, {chunks, used, trav, _trunc} ->
      concept = entry.concept
      body = concept.body
      tokens = estimate_tokens(body, chars_per_token)
      citations = citation_urls(concept)

      chunk = %{
        concept_id: concept.id,
        title: Concept.display_title(concept),
        type: concept.type,
        body: body,
        depth: entry.depth,
        tokens: tokens,
        citations: citations
      }

      step = %{concept_id: concept.id, depth: entry.depth, score: entry.score}

      cond do
        budget == :infinity ->
          {:cont, {[chunk | chunks], used + tokens, [step | trav], false}}

        used + tokens <= budget ->
          {:cont, {[chunk | chunks], used + tokens, [step | trav], false}}

        chunks == [] ->
          truncated_body = truncate_to_tokens(body, budget, chars_per_token)
          chunk = %{chunk | body: truncated_body, tokens: budget}

          {:halt, {[chunk], budget, [step], true}}

        true ->
          {:halt, {chunks, used, trav, true}}
      end
    end)
    |> then(fn {chunks, used, trav, truncated} ->
      {Enum.reverse(chunks), used, Enum.reverse(trav), truncated}
    end)
  end

  defp estimate_tokens(text, chars_per_token) do
    text |> String.length() |> Kernel./(chars_per_token) |> Float.ceil() |> trunc() |> max(1)
  end

  defp truncate_to_tokens(text, budget, chars_per_token) do
    max_chars = max(budget * chars_per_token, 0)
    String.slice(text, 0, max_chars) <> if(max_chars < String.length(text), do: "…", else: "")
  end

  defp citation_urls(%Concept{links: links, resource: resource}) do
    external =
      links
      |> Enum.filter(&(&1.kind == :external))
      |> Enum.map(& &1.target)

    case resource do
      nil -> external
      "" -> external
      res -> Enum.uniq([res | external])
    end
  end
end
