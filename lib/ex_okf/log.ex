defmodule ExOKF.Log do
  @moduledoc """
  An OKF `log.md` reserved document (OKF §7).

  Logs record the history of changes for a directory scope as a flat list of
  date-grouped entries, newest first. Date headings must use ISO 8601
  `YYYY-MM-DD` form.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `path` | `String.t()` | Bundle-relative path. Example: `"log.md"` or `"tables/log.md"`. |
  | `directory` | `String.t()` | Parent directory (`""` for bundle root). |
  | `body` | `String.t()` | Full markdown content of the log file. |
  | `entries` | `[t:entry/0]` | Flattened date-grouped bullets parsed from `body`. |

  ## Example

      %ExOKF.Log{
        path: "log.md",
        directory: "",
        body: \"\"\"
        # Directory Update Log

        ## 2026-05-28
        * **Update**: Added customers table documentation.

        ## 2026-05-22
        * **Creation**: Established sales dataset.
        \"\"\",
        entries: [
          %{date: "2026-05-28", text: "**Update**: Added customers table documentation."},
          %{date: "2026-05-22", text: "**Creation**: Established sales dataset."}
        ]
      }
  """

  @typedoc """
  A single log bullet under a date heading.

  * `:date` (`String.t()`) — ISO 8601 date from the `## YYYY-MM-DD` heading
  * `:text` (`String.t()`) — bullet body, often starting with `**Update**` / `**Creation**`
  """
  @type entry :: %{date: String.t(), text: String.t()}

  @typedoc """
  An OKF log document.

  See the module documentation for field meanings and a full example.
  """
  @type t :: %__MODULE__{
          path: String.t(),
          directory: String.t(),
          body: String.t(),
          entries: [entry()]
        }

  @enforce_keys [:path, :directory]
  defstruct path: nil, directory: "", body: "", entries: []
end
