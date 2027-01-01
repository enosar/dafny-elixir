for n <- [-13, 0, 7, 100] do
  expected =
    {n + 100, n * 2, (n + 4) * 3, n - 5, n + 2, n, n, if(n >= 0, do: 1, else: 0), n + 7, abs(n)}

  ^expected = DafnyElixir.M_Foreign.df_Observe(n)
  expected_capture = n + 100
  ^expected_capture = DafnyElixir.M_Foreign.df_Capture(n)
end

# Both directions cross the native/Dafny closure boundary with actual calls.
closure = DafnyElixir.M_Policies.df_Make(20)
33 = AdvancedNative.Adapter.consume(closure, -9)
16 = DafnyElixir.M_Policies.df_Consume(AdvancedNative.Adapter.produce(20), 5)
{:ok, server} = AdvancedNative.PolicyServer.start_link()
{true, 0} = GenServer.call(server, {:admit, 0})
{false, 1} = GenServer.call(server, {:admit, -1})
{true, 1} = GenServer.call(server, {:admit, 10})
{false, 2} = GenServer.call(server, {:admit, 11})
:ok = GenServer.stop(server)

try do
  DafnyElixir.M_Foreign.df_Explode(42)
  raise "native exception was swallowed"
rescue
  error in ArgumentError ->
    "native-rejected-42" = Exception.message(error)
end

IO.puts("advanced-interop-ok")
