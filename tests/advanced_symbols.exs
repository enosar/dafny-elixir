for n <- [-17, 0, 31] do
  first = n + 29
  second = n + 31
  ^first = apply(DafnyElixir.M_Advanced, :"df_Tick'", [n])
  ^second = apply(DafnyElixir.M_Advanced, :df_Tick_, [n])
end

18 = DafnyElixir.M_AdvancedLibrary.df_Offset(1)
6 = DafnyElixir.M_AdvancedLibrary.M_Nested.df_Scale(2)
IO.puts("advanced-symbols-ok")
