defmodule Sample do
  @moduledoc """
  The model domain bounds max_attempts to 0..32, not the outcomes list.
  Validation establishes the verified nat/bool ABI; the three generated
  modules perform backoff, deadline truncation, and first-success stopping.
  """

  def evaluate(%{
        "base_delay" => base,
        "cap" => cap,
        "max_attempts" => maximum,
        "elapsed" => elapsed,
        "deadline" => deadline,
        "outcomes" => outcomes
      })
      when is_integer(base) and base >= 0 and is_integer(cap) and cap >= 0 and
             is_integer(maximum) and maximum >= 0 and maximum <= 32 and
             is_integer(elapsed) and elapsed >= 0 and
             is_integer(deadline) and deadline >= 0 and is_list(outcomes) do
    if Enum.all?(outcomes, &is_boolean/1) do
      result =
        base
        |> DafnyElixir.M_RetryBackoff.df_Generate(cap, maximum)
        |> DafnyElixir.M_RetryDeadline.df_Build(elapsed, deadline)
        |> DafnyElixir.M_RetryOutcome.df_Run(List.to_tuple(outcomes))

      %{
        "status" => "ok",
        "delays" => result |> DafnyElixir.M_RetryOutcome.df_Delays() |> Tuple.to_list(),
        "scheduled" => result |> DafnyElixir.M_RetryOutcome.df_Scheduled() |> Tuple.to_list(),
        "attempted" => result |> DafnyElixir.M_RetryOutcome.df_Attempted() |> Tuple.to_list(),
        "succeeded" => result |> DafnyElixir.M_RetryOutcome.df_Succeeded() |> decode_bool()
      }
    else
      invalid()
    end
  end

  def evaluate(_input), do: invalid()

  defp decode_bool(true), do: true
  defp decode_bool(false), do: false

  defp invalid, do: %{"status" => "error", "reason" => "invalid_retry_schedule"}
end
