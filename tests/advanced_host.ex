defmodule AdvancedNative.PolicyServer do
  use GenServer
  def start_link, do: GenServer.start_link(__MODULE__, 0)
  @impl true
  def init(count), do: {:ok, count}
  @impl true
  def handle_call({:admit, value}, _from, count) do
    accepted = DafnyElixir.M_Policies.df_Accept(value)
    {:reply, {accepted, count}, count + if(accepted, do: 1, else: 0)}
  end
end
