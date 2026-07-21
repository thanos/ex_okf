defmodule ExOKF.TestSupport do
  @moduledoc false

  def fixtures_root do
    Path.expand("../fixtures", __DIR__)
  end

  def minimal_fixture_path do
    Path.join(fixtures_root(), "minimal")
  end

  def sample_fixture_path do
    Path.join(fixtures_root(), "sample")
  end

  def sample_bundle do
    {:ok, bundle} = ExOKF.load(sample_fixture_path())
    bundle
  end

  def minimal_bundle do
    {:ok, bundle} = ExOKF.load(minimal_fixture_path())
    bundle
  end

  def write_temp_bundle(files) when is_map(files) do
    dir =
      Path.join(
        System.tmp_dir!(),
        "ex_okf_test_#{System.unique_integer([:positive])}_#{:erlang.phash2(make_ref())}"
      )

    File.rm_rf!(dir)
    File.mkdir_p!(dir)

    Enum.each(files, fn {rel, content} ->
      abs = Path.join(dir, rel)
      File.mkdir_p!(Path.dirname(abs))
      File.write!(abs, content)
    end)

    dir
  end
end
