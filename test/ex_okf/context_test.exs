defmodule ExOKF.ContextTest do
  use ExUnit.Case, async: true

  test "errors on unknown concept" do
    bundle = ExOKF.TestSupport.minimal_bundle()
    assert {:error, {:unknown_concept, "nope"}} = ExOKF.context(bundle, "nope")
  end

  test "respects token budget and truncates" do
    bundle = ExOKF.TestSupport.sample_bundle()
    assert {:ok, ctx} = ExOKF.context(bundle, "tables/orders", depth: 2, token_budget: 30)
    assert ctx.tokens_used <= 30
    assert ctx.truncated or length(ctx.chunks) >= 1
    assert ExOKF.Context.to_prompt(ctx) =~ "tables/orders"
  end

  test "can exclude seed" do
    bundle = ExOKF.TestSupport.sample_bundle()
    assert {:ok, ctx} = ExOKF.context(bundle, "tables/orders", depth: 1, include_seed: false)
    refute Enum.any?(ctx.chunks, &(&1.concept_id == "tables/orders" and &1.depth == 0))
  end
end
