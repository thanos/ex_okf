defmodule ExOKF.QueryTest do
  use ExUnit.Case, async: true

  setup do
    {:ok, bundle: ExOKF.TestSupport.sample_bundle()}
  end

  test "get/2", %{bundle: bundle} do
    assert ExOKF.Query.get(bundle, "tables/orders").title == "Orders"
    assert ExOKF.Query.get(bundle, "missing") == nil
  end

  test "types and tags", %{bundle: bundle} do
    assert "BigQuery Table" in ExOKF.Query.types(bundle)
    assert "sales" in ExOKF.Query.tags(bundle)
  end

  test "backlinks", %{bundle: bundle} do
    bl = ExOKF.Query.backlinks(bundle, "tables/customers")
    assert Enum.any?(bl, &(&1.id == "tables/orders"))
  end

  test "regex and has_resource filters", %{bundle: bundle} do
    assert ExOKF.query(bundle, type: ~r/Table/) |> length() == 2
    assert ExOKF.query(bundle, id: ~r/^tables\//) |> length() == 2
    assert ExOKF.query(bundle, has_resource: true) |> length() == 3
  end
end
