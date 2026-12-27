# ProjetoFinalBD

## Ordem de execução (base `neondb`, como `neondb_owner`)
1. `Parte B/CreateTables.sql` (apaga e recria as tabelas)
2. `Parte B/InsertTables.sql`
3. `Parte B/Triggers.sql` (depois dos dados, para o stock inicial não ser descontado duas vezes)
4. `Parte C/objetos.sql`
5. `Parte G/G_Cloud.sql` (na Neon) **ou** `Parte E/E_Seguranca.sql` (local, como superutilizador)
6. `Parte C/consultas.sql`
7. `Parte F/F_Otimizacao.sql`
8. `Parte D/processo_transacional.sql` (uma vez após os passos 1 e 2; os casos 2 e 3 dão erro de propósito)

Os ficheiros `Parte D/concorrencia_*.sql` correm em duas sessões separadas (A e B).
