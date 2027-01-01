defmodule ProjectFeatureStress.Request do
  @enforce_keys [:id, :input]
  defstruct [:id, :input]
end

defprotocol ProjectFeatureStress.Evaluate do
  @spec evaluate(t()) :: {String.t(), term()}
  def evaluate(request)
end

defimpl ProjectFeatureStress.Evaluate, for: ProjectFeatureStress.Request do
  def evaluate(%ProjectFeatureStress.Request{id: id, input: input}) do
    {id, Sample.evaluate(input)}
  end
end

defmodule ProjectFeatureStress.Macros do
  defmacro evaluate_once(expression) do
    quote do
      request = unquote(expression)
      ProjectFeatureStress.Evaluate.evaluate(request)
    end
  end
end

defmodule ProjectFeatureStress.IntentionalTaskError do
  defexception message: "intentional feature-stress task failure", token: nil
end

defmodule ProjectFeatureStress.Server do
  use GenServer

  def start_link(options), do: GenServer.start_link(__MODULE__, options)

  @impl true
  def init(_options), do: {:ok, %{invocations: 0}}

  @impl true
  def handle_call(:snapshot, _from, state), do: {:reply, state, state}

  def handle_call({:evaluate, input}, _from, %{invocations: previous} = state) do
    value = Sample.evaluate(input)
    invocations = previous + 1
    {:reply, {value, invocations}, %{state | invocations: invocations}}
  end
end

defmodule ProjectFeatureStress do
  require ProjectFeatureStress.Macros

  alias ProjectFeatureStress.{IntentionalTaskError, Macros, Request, Server}

  @timeout 30_000

  # These are trusted native hosts around the real sample, not generated OTP code.
  # Keep the handler on stderr even after returning: task crash reports can be queued.
  def run(requests) when is_list(requests) do
    # logger_std_h forbids changing its output type in place. Recreate the
    # handler with its existing filters/formatter rather than suppressing logs.
    {:ok, %{module: handler_module} = handler_config} = :logger.get_handler_config(:default)

    stderr_config =
      handler_config
      |> Map.drop([:id, :module])
      |> Map.update!(:config, &Map.put(&1, :type, :standard_error))

    :ok = :logger.remove_handler(:default)
    :ok = :logger.add_handler(:default, handler_module, stderr_config)

    Enum.each(requests, fn
      {id, _input} when is_binary(id) -> :ok
      invalid -> raise ArgumentError, "invalid feature request: #{inspect(invalid)}"
    end)

    ids = Enum.map(requests, &elem(&1, 0))
    assert!(MapSet.size(MapSet.new(ids)) == length(ids), "duplicate request IDs")

    [
      {"capture_pipe", capture_pipe(requests)},
      {"lazy_stream", lazy_stream(requests)},
      {"protocol_macro", protocol_macro(requests)},
      {"tasks", tasks(requests)},
      {"supervised_restart", supervised_restart(requests)}
    ]
    |> Enum.flat_map(fn {mode, results} ->
      result_ids = Enum.map(results, &elem(&1, 0))

      assert!(
        length(result_ids) == length(ids) and MapSet.new(result_ids) == MapSet.new(ids),
        "#{mode} did not preserve every request ID exactly once"
      )

      Enum.map(results, fn {id, value} ->
        %{"id" => id <> "|" <> mode, "value" => value}
      end)
    end)
  end

  defp capture_pipe(requests) do
    evaluate = &Sample.evaluate/1

    Enum.map(requests, fn {id, input} ->
      token = make_ref()

      bind = fn captured_id when is_binary(captured_id) ->
        fn value -> {token, captured_id, value, [:captured]} end
      end

      capture = bind.(id)

      invoke = fn {^token, ^id, value, [:captured]} ->
        {id, evaluate.(value), [:evaluated, :captured]}
      end

      input
      |> capture.()
      |> invoke.()
      |> then(fn {^id, value, [:evaluated, :captured]} -> {id, value} end)
    end)
  end

  defp lazy_stream(requests) do
    counter = make_ref()
    Process.put(counter, %{})

    try do
      stream =
        requests
        |> Stream.chunk_every(7)
        |> Stream.flat_map(fn chunk ->
          # This comprehension only runs when its chunk is demanded.
          reversed = for request <- chunk, reduce: [] do
            acc -> [request | acc]
          end

          Enum.reverse(reversed)
        end)
        # Filter request metadata, never domain inputs, including malformed inputs.
        |> Stream.filter(fn {id, _input} -> is_binary(id) end)
        |> Stream.map(fn request ->
          with {id, input} when is_binary(id) <- request do
            count_invocation(counter, id)
            {id, Sample.evaluate(input)}
          else
            invalid -> raise ArgumentError, "invalid lazy request: #{inspect(invalid)}"
          end
        end)

      assert!(Process.get(counter) == %{}, "Stream construction evaluated an input")
      results = Enum.to_list(stream)
      expected_counts = Map.new(requests, fn {id, _input} -> {id, 1} end)

      assert!(
        Process.get(counter) == expected_counts,
        "lazy consumption must evaluate every input exactly once"
      )

      assert!(
        Enum.map(results, &elem(&1, 0)) == Enum.map(requests, &elem(&1, 0)),
        "lazy chunk/comprehension traversal changed request order"
      )

      results
    after
      Process.delete(counter)
    end
  end

  defp protocol_macro(requests) do
    counter = make_ref()
    Process.put(counter, %{})

    try do
      results =
        Enum.map(requests, fn {id, input} ->
          # The macro also binds `request`, but its hygienic binding must not
          # replace this caller binding. Its side-effecting argument runs once.
          request = {:caller_binding, id}

          result =
            Macros.evaluate_once(
              (
                count_invocation(counter, id)
                %Request{id: id, input: input}
              )
            )

          assert!(request == {:caller_binding, id}, "macro captured the caller binding")
          {^id, _value} = result
          result
        end)

      expected_counts = Map.new(requests, fn {id, _input} -> {id, 1} end)

      assert!(
        Process.get(counter) == expected_counts,
        "macro argument must be evaluated exactly once per request"
      )

      results
    after
      Process.delete(counter)
    end
  end

  defp tasks(requests) do
    {:ok, supervisor} = Task.Supervisor.start_link()
    token = make_ref()
    jobs = [{:expected_failure, token} | Enum.map(requests, &{:request, &1})]

    try do
      {results, failures} =
        supervisor
        |> Task.Supervisor.async_stream_nolink(jobs, &task_job/1,
          max_concurrency: 4,
          ordered: false,
          timeout: @timeout,
          on_timeout: :kill_task
        )
        |> Enum.reduce({[], 0}, fn
          {:ok, {id, value}}, {results, failures} when is_binary(id) ->
            {[{id, value} | results], failures}

          {:exit, {%IntentionalTaskError{token: ^token}, stacktrace}}, {results, failures}
          when is_list(stacktrace) ->
            {results, failures + 1}

          unexpected, _acc ->
            raise "unexpected task outcome: #{inspect(unexpected)}"
        end)

      assert!(failures == 1, "intentional task failure was not observed exactly once")
      assert!(Process.alive?(supervisor), "worker failure killed its task supervisor")
      results
    after
      Supervisor.stop(supervisor, :normal, @timeout)
    end
  end

  defp task_job({:request, {id, input}}), do: {id, Sample.evaluate(input)}

  defp task_job({:expected_failure, token}) do
    raise IntentionalTaskError, token: token
  end

  defp supervised_restart(requests) do
    {:ok, supervisor} = Supervisor.start_link([{Server, []}], strategy: :one_for_one)

    try do
      [{Server, first_pid, :worker, [Server]}] = Supervisor.which_children(supervisor)
      %{invocations: 0} = GenServer.call(first_pid, :snapshot, @timeout)
      {before_restart, after_restart} = Enum.split(requests, div(length(requests), 2))
      first_results = server_results(first_pid, before_restart)
      first_count = length(before_restart)
      %{invocations: ^first_count} = GenServer.call(first_pid, :snapshot, @timeout)

      monitor = Process.monitor(first_pid)

      try do
        # Exercise deterministic explicit supervisor termination/restart, not an
        # assumed automatic restart race or business-state persistence.
        :ok = Supervisor.terminate_child(supervisor, Server)

        receive do
          {:DOWN, ^monitor, :process, ^first_pid, :shutdown} -> :ok
          {:DOWN, ^monitor, :process, ^first_pid, reason} ->
            raise "unexpected supervised child termination: #{inspect(reason)}"
        after
          @timeout -> raise "supervised child did not terminate"
        end
      after
        Process.demonitor(monitor, [:flush])
      end

      assert!(not Process.alive?(first_pid), "terminated child is still alive")
      [{Server, :undefined, :worker, [Server]}] = Supervisor.which_children(supervisor)
      {:ok, second_pid} = Supervisor.restart_child(supervisor, Server)
      assert!(second_pid != first_pid, "restart did not create a distinct process")
      %{invocations: 0} = GenServer.call(second_pid, :snapshot, @timeout)
      second_results = server_results(second_pid, after_restart)
      second_count = length(after_restart)
      %{invocations: ^second_count} = GenServer.call(second_pid, :snapshot, @timeout)
      assert!(Process.alive?(supervisor), "restart lost its supervisor")
      first_results ++ second_results
    after
      Supervisor.stop(supervisor, :normal, @timeout)
    end
  end

  defp server_results(pid, requests) do
    {results, final_count} =
      Enum.map_reduce(requests, 0, fn {id, input}, previous ->
        {value, count} = GenServer.call(pid, {:evaluate, input}, @timeout)
        assert!(count == previous + 1, "server invocation counter skipped a state")
        {{id, value}, count}
      end)

    assert!(final_count == length(requests), "server invocation count is incorrect")
    results
  end

  defp count_invocation(counter, id) do
    Process.put(counter, Map.update(Process.get(counter), id, 1, &(&1 + 1)))
  end

  defp assert!(true, _message), do: :ok
  defp assert!(false, message), do: raise(message)
end
