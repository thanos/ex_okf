defmodule ExOKF.DiagnosticsTest do
  use ExUnit.Case, async: true

  alias ExOKF.{Diagnostic, Diagnostics}

  test "aggregation helpers" do
    d1 = %Diagnostic{severity: :error, code: :a, message: "e", path: "a.md"}
    d2 = %Diagnostic{severity: :warning, code: :b, message: "w"}

    diags =
      Diagnostics.new()
      |> Diagnostics.add(d1)
      |> Diagnostics.concat([d2])

    assert Diagnostics.errors?(diags)
    assert Diagnostics.counts(diags) == %{error: 1, warning: 1, info: 0}
    assert Diagnostic.format(d1) =~ "error: e (a.md)"
    assert Diagnostics.format(diags) =~ "warning: w"
  end
end
