# Componente C — SQL e programação da base de dados

## Consultas

| Objetivo | Funcionalidades SQL | Resultado esperado (com seed) |
|---|---|---|
| Por médico, nº consultas realizadas e total tratamentos | JOIN, LEFT JOIN, COUNT DISTINCT, SUM, COALESCE, GROUP BY | m4 485; m3 375; m2 310; m1 260 |
| Pacientes acima da média de consultas realizadas | JOIN, GROUP BY, HAVING, subconsulta com AVG | p1, p3, p4, p5 (2 realizadas cada) |
| Materiais nunca consumidos | EXCEPT | id_material = 5 (Máscaras cirúrgicas) |
| Pacientes com consulta realizada e cancelada | INTERSECT | id_paciente = 2 |
| Contactos de médicos e rececionistas ativos | UNION | lista combinada |
| Top 3 médicos por total de tratamentos | CTE, LEFT JOIN, agregação | m4 485; m3 375; m2 310 |
| Dias de nov/2026 com nº consultas (inclui dias sem) | CTE recursiva, LEFT JOIN | dias 01..30 |
| Ranking de médicos por total | Window function RANK() | m4=1, m3=2, m2=3, m1=4 |

## Objetos programados

- **Funções `fn_total_consulta` e `fn_total_pago_consulta`** — `STABLE` porque leem tabelas: o resultado pode mudar entre transações, mas não dentro da mesma.
- **VIEW `vw_consulta_resumo`** — por consulta: total de tratamentos, total pago e saldo.
- **Procedure `pr_registar_consumo`** — valida quantidade, bloqueia a linha do material (`FOR UPDATE`), verifica stock, desconta e insere/atualiza `consumo_material`.
- **Triggers** — regras de negócio: só consultas `Realizada` têm tratamentos/consumos; soma de pagamentos ≤ total dos tratamentos; sem sobreposição de consultas do mesmo médico.

## Como testar

Executar depois de `CreateTables.sql` e `InsertTables.sql`:

-- Ver view
SELECT id_consulta, total_tratamentos, total_pago, saldo
FROM vw_consulta_resumo
WHERE id_consulta IN (1, 9, 13, 15)
ORDER BY id_consulta;
-- Esperado: 1→35/35/0; 9→450/450/0; 13→0/0/0; 15→25/0/25

-- Testar procedure (dentro de transação, reverter)
BEGIN;
CALL pr_registar_consumo(18, 1, 1);
SELECT stock_atual FROM material WHERE id_material = 1; -- 108
ROLLBACK;
-- stock volta a 109

-- Testar triggers (devem falhar)
INSERT INTO tratamento_realizado
  (id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado)
VALUES (999, 16, 1, 1, 25.00); -- consulta 16 é 'Marcada' → erro

INSERT INTO pagamento
  (id_pagamento, id_consulta, id_rececionista, valor, data_pagamento)
VALUES (999, 15, 1, 30.00, CURRENT_DATE); -- total tratamentos=25 → erro

INSERT INTO consulta
  (id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado)
VALUES (999, 1, 1, '2026-11-03 09:15', '2026-11-03 09:45', 'Marcada');
-- sobreposição com consulta 1 do médico 1 → erro