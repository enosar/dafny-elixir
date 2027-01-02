defmodule Opportunity.AccessChains do
  @moduledoc false
  alias DafnyElixir.M_AccessPolicy, as: Policy
  alias DafnyElixir.M_AccessRole, as: Role
  alias DafnyElixir.M_AccessAccount, as: Account
  alias DafnyElixir.M_AccessResourceLock, as: Lock
  alias DafnyElixir.M_OpportunityPipelineSafety, as: Safety
  alias DafnyElixir.Runtime
  @viewer {:"AccessTypes.Role.Viewer"}
  @operator {:"AccessTypes.Role.Operator"}
  @admin {:"AccessTypes.Role.Admin"}
  @read {:"AccessTypes.Command.Read"}
  @write {:"AccessTypes.Command.Write"}
  @delete {:"AccessTypes.Command.Delete"}
  @decision :"AccessTypes.Decision.Decision"
  @ok {:"AccessTypes.Reason.Ok"}
  @denied {:"AccessTypes.Reason.RoleDenied"}
  @disabled {:"AccessTypes.Reason.Disabled"}
  @locked {:"AccessTypes.Reason.Locked"}

  def cases do
    edges = for role <- [@viewer, @operator, @admin], enabled <- [false, true],
      locked <- [false, true], owner <- [false, true] do
      pair("truth_#{elem(role, 0)}_#{enabled}_#{locked}_#{owner}", {@read, @write, @delete},
        role, enabled, locked, owner, false)
    end
    empty = pair("empty", {}, @viewer, true, true, false, false)
    measured = for size <- [128, 512, 2048], {name, role, locked, owner} <-
      [{"operator_locked", @operator, true, false}, {"admin_owner", @admin, true, true}] do
      tags = {@read, @write, @delete}
      commands = List.to_tuple(for index <- 0..(size - 1), do: elem(tags, rem(index, 3)))
      pair("#{name}_#{size}", commands, role, true, locked, owner, true)
    end
    List.flatten(edges ++ [empty] ++ measured)
  end

  defp pair(id, commands, role, enabled, locked, owner, measure) do
    # Expected values are independently derived from the verified policy truth table.
    expected = commands |> Tuple.to_list() |> Enum.map(fn command ->
      role_allowed = case {role, command} do
        {_, @read} -> true
        {@admin, _} -> true
        {@operator, @write} -> true
        _ -> false
      end
      account_allowed = enabled and role_allowed
      final_allowed = account_allowed and (not locked or owner or command == @read)
      reason = cond do
        not enabled -> @disabled
        not role_allowed -> @denied
        locked and not owner and command != @read -> @locked
        true -> @ok
      end
      {@decision, command, role_allowed, account_allowed, final_allowed, reason}
    end) |> List.to_tuple()
    for {family, candidate} <- [{"closed_chain_fusion", &fused_stages/5},
                                {"closed_chain_scalar_replacement", &fused_policy/5}] do
      %{id: "access_#{family}_#{id}", family: family, size: tuple_size(commands), measure: measure,
        baseline: fn -> Policy.df_Evaluate(commands, role, enabled, locked, owner) end,
        candidate: fn -> candidate.(commands, role, enabled, locked, owner) end,
        expected: expected,
        note: "Actual pure AccessPolicy chain; preserve command, role/account/final flags and reason precedence. First prototype keeps generated leaf calls; second also replaces intermediate records/selectors. No opaque stages are fused."}
    end
  end

  def fused_stages(commands, role, enabled, locked, owner) do
    Runtime.seq_length(commands)
    commands |> Tuple.to_list() |> Enum.map(fn command ->
      command |> Role.df_GrantOne(role) |> Account.df_RestrictOne(enabled)
        |> Lock.df_RestrictOne(locked, owner)
    end) |> List.to_tuple()
  end

  def fused_policy(commands, role, enabled, locked, owner) do
    Runtime.seq_length(commands)
    commands |> Tuple.to_list() |> Enum.map(fn command ->
      granted = Role.df_HasGrant(command, role)
      account = enabled and granted
      allowed = account and (not locked or owner or command == @read)
      reason = cond do
        not enabled -> @disabled
        not granted -> @denied
        locked and not owner and command != @read -> @locked
        true -> @ok
      end
      {@decision, command, granted, account, allowed, reason}
    end) |> List.to_tuple()
  end

  def pipe_syntax(x), do: x |> pipe_first() |> pipe_second()
  def nested_syntax(x), do: pipe_second(pipe_first(x))
  defp pipe_first(x), do: x + 1
  defp pipe_second(x), do: x * 3

  def beam_targets do
    [%{module: "DafnyElixir.M_AccessPolicy", function: "df_Evaluate", arity: 5, label: "actual three-module generated policy chain"},
     %{module: "DafnyElixir.M_AccessRole", function: "df_GrantOne", arity: 2, label: "generated policy leaf already binds HasGrant once"},
     %{module: "DafnyElixir.M_AccessAccount", function: "df_RestrictOne", arity: 2, label: "generated repeated decision projections"},
     %{module: "Opportunity.AccessChains", function: "fused_stages", arity: 5, label: "one traversal; same generated leaf callees"},
     %{module: "Opportunity.AccessChains", function: "fused_policy", arity: 5, label: "one traversal plus intermediate record replacement"},
     %{module: "Opportunity.AccessChains", function: "pipe_syntax", arity: 1, label: "native pipe macro syntax"},
     %{module: "Opportunity.AccessChains", function: "nested_syntax", arity: 1, label: "equivalent native nested calls"}]
  end

  def semantics do
    for value <- [-1_267_650_600_228_229_401_496_703_205_376, -7, 0, 9] do
      unless pipe_syntax(value) === nested_syntax(value), do: raise("pipe/nested value mismatch")
    end
    stage_order = observation(false, false)
    fused_order = observation(true, false)
    unless stage_order === %{outcome: "return", values: [22, 24], events: ["f:1", "f:2", "g:11", "g:12"]},
      do: raise("unexpected generated stage order")
    unless fused_order === %{outcome: "return", values: [22, 24], events: ["f:1", "g:11", "f:2", "g:12"]},
      do: raise("unexpected naive fused order")
    stage_throw = observation(false, true)
    fused_throw = observation(true, true)
    unless stage_throw === %{outcome: "throw", values: [], events: ["f:1", "f:2", "g:11"]} and
           fused_throw === %{outcome: "throw", values: [], events: ["f:1", "g:11"]},
      do: raise("unexpected stage/fusion exception ordering")
    [%{id: "pipe_macro_values", checked: 4, status: "passed"},
     %{id: "opaque_pipeline_fusion_order", equivalent: false, generated: stage_order, naive_fused: fused_order,
       note: "Equal final values do not justify changing whole-stage callback order."},
     %{id: "opaque_pipeline_fusion_throw", equivalent: false, generated: stage_throw, naive_fused: fused_throw,
       note: "Naive fusion skips callbacks that originally ran before a later-stage failure."}]
  end

  defp observation(fused, fail) do
    key = make_ref()
    Process.put(key, [])
    f = fn value -> Process.put(key, ["f:#{value}" | Process.get(key)]); value + 10 end
    g = fn value ->
      Process.put(key, ["g:#{value}" | Process.get(key)])
      if fail and value == 11, do: throw(:stop)
      value * 2
    end
    try do
      result = try do
        values = if fused do
          List.to_tuple(for x <- [1, 2], do: g.(f.(x)))
        else
          Safety.df_TwoStages({1, 2}, f, g)
        end
        %{outcome: "return", values: Tuple.to_list(values)}
      catch
        :throw, :stop -> %{outcome: "throw", values: []}
      end
      Map.put(result, :events, Enum.reverse(Process.get(key)))
    after
      Process.delete(key)
    end
  end
end
