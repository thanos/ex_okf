defmodule ExOKF.ValidatorTest do
  use ExUnit.Case, async: true

  alias ExOKF.Diagnostics

  test "broken links are warnings not errors" do
    bundle = ExOKF.TestSupport.sample_bundle()
    assert {:ok, diags} = ExOKF.validate(bundle)

    assert Enum.any?(
             Diagnostics.by_severity(diags, :warning),
             &(&1.code == :broken_internal_link)
           )

    refute Diagnostics.errors?(diags)
  end

  test "missing recommended fields warn" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "sparse.md" => """
        ---
        type: Metric
        ---

        Just a type.
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    {:ok, diags} = ExOKF.validate(bundle)
    codes = Enum.map(diags.entries, & &1.code)
    assert :missing_recommended_field in codes
  end

  test "invalid timestamp and empty index warn; log order warns" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "thing.md" => """
        ---
        type: Reference
        title: Thing
        description: x
        resource: https://example.com
        tags: [a]
        timestamp: not-a-date
        ---

        body
        """,
        "index.md" => "",
        "log.md" => """
        # Log

        ## 2026-01-01
        * **Update**: older listed first

        ## 2026-05-01
        * **Update**: newer listed second
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    {:ok, diags} = ExOKF.validate(bundle)
    codes = Enum.map(diags.entries, & &1.code)
    assert :invalid_timestamp in codes
    assert :empty_index in codes
    assert :log_not_newest_first in codes
  end

  test "invalid log date headings warn" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "thing.md" => """
        ---
        type: Reference
        title: Thing
        description: x
        resource: https://example.com
        tags: [a]
        timestamp: 2026-01-01T00:00:00Z
        ---

        body
        """,
        "log.md" => """
        # Log

        ## May 22
        * **Update**: bad date
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    {_status, diags} = ExOKF.validate(bundle)
    assert Enum.any?(diags.entries, &(&1.code == :invalid_log_date_heading))
  end
end
