# ExOKF parse/validate micro-benchmarks (scaffold for v0.2)

# Run with: mix run bench/parser_bench.exs

fixture = Path.expand("../test/fixtures/sample", __DIR__)

Benchee.run(
  %{
    "load" => fn -> {:ok, _} = ExOKF.load(fixture) end,
    "load+validate" => fn ->
      {:ok, bundle} = ExOKF.load(fixture)
      ExOKF.validate(bundle)
    end
  },
  time: 1,
  memory_time: 0.5
)
