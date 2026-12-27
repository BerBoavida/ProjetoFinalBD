# Componente D — Transações e Concorrência

## 1. Enquadramento e processo transacional

O processo transacional escolhido é a **conclusão de uma consulta** (`estado = 'Realizada'`), que agrega numa única unidade de trabalho:

1. Atualização do estado da consulta e registo do diagnóstico.
2. Inserção dos tratamentos realizados na consulta (`tratamento_realizado`).
3. Registo dos consumos de materiais clínicos (`consumo_material`), com desconto automático de stock.
4. Registo do pagamento associado à consulta (`pagamento`).

**Justificação:** este processo abrange quatro tabelas (`consulta`, `tratamento_realizado`, `consumo_material`, `pagamento`) e várias regras de negócio (RN1, RN4, RN6, RN8 e RN9). Se qualquer operação intermédia falhar — por exemplo, stock insuficiente, pagamento superior ao total dos tratamentos ou tentativa de registar tratamentos numa consulta não realizada — a transação deve ser revertida integralmente, garantindo que a base de dados nunca fica num estado parcial ou inconsistente.

---

## 2. Invariantes de domínio preservadas

As transações e os mecanismos de concorrência asseguram as seguintes invariantes:

- Toda a consulta tem exatamente um médico e um paciente.
- `data_hora_fim > data_hora_inicio`.
- Um médico não pode ter consultas com horários sobrepostos (RN1).
- Só é permitido registar tratamentos realizados e consumos de material em consultas com `estado = 'Realizada'` (RN4).
- O stock de qualquer material nunca pode ser negativo (RN6).
- A soma dos pagamentos de uma consulta não pode exceder o total dos tratamentos realizados (`quantidade × preco_aplicado`) (RN8).
- Não são aceites pagamentos em consultas canceladas (RN9).
- O NIF não se repete entre pacientes e funcionários (RN10).
- Pacientes e funcionários são desativados (`ativo = false`), preservando o histórico.

---

## 3. Cenários de `COMMIT` e `ROLLBACK`

Os cenários estão implementados em `processo_transacional.sql` e devem ser executados sobre os dados de teste (`CreateTables.sql` → `InsertTables.sql` → `Triggers.sql`).

| Caso | Operação executada | Mecanismo / regra | Resultado |
|---|---|---|---|
| **1** | Consulta 16: atualização para `Realizada` + tratamento realizado 19 (60,00 €) + consumos dos materiais 1 e 2 + pagamento 17 (60,00 €) | Operações válidas; trigger de pagamento confirma `pago ≤ total` | **`COMMIT`** — tudo persiste; `vw_consulta_resumo` mostra total 60,00 €, pago 60,00 € e saldo 0,00 €; stock dos materiais 1 e 2 desce 1 unidade |
| **2** | Consulta 17: atualização para `Realizada` + tratamento realizado 20 + consumo de 5 unidades do material 9 (stock disponível: 3) | `fn_consumo_stock` deteta `stock < quantidade` → `check_violation` (23514) | **`ROLLBACK`** — nada persiste; a consulta continua `Marcada` e o stock do material 9 mantém-se em 3 |
| **3** | Consulta 18: atualização para `Realizada` + tratamento realizado 21 (25,00 €) + pagamento de 30,00 € | `fn_pagamento_valido` deteta `pago (30) > total (25)` → `check_violation` (23514) | **`ROLLBACK`** — nada persiste; não ficam tratamento nem pagamento registados |

### Interpretação

- O **`COMMIT`** confirma a atomicidade em caso de sucesso: as quatro operações ficam visíveis em conjunto.
- O **`ROLLBACK`** demonstra que um erro disparado por um trigger (não apenas por um `RAISE EXCEPTION` explícito na aplicação) aborta a transação e reverte todas as alterações anteriores. Não ficam registos "órfãos" (por exemplo, consulta `Realizada` sem tratamento ou pagamento acima do total).

---

## 4. Cenários de concorrência (duas sessões independentes)

Para demonstrar concorrência real é necessário abrir **duas ligações independentes** ao PostgreSQL (por exemplo, duas janelas `psql` ou duas *connections* distintas no DBeaver — não duas abas na mesma sessão). O bloqueio é controlado por `SELECT ... FOR UPDATE` dentro das funções de trigger.

### 4.1. Conflito de stock no mesmo material (`concorrencia_sessao_a.sql` / `concorrencia_sessao_b.sql`)

O material 9 (*Gel branqueador*) tem `stock_atual = 3` no seed.

| Passo | Sessão A (ligação 1) | Sessão B (ligação 2) |
|---|---|---|
| 1 | `BEGIN;`<br>`INSERT INTO consumo_material (16, 9, 2);` | — |
| 2 | O trigger `fn_consumo_stock` executa `SELECT stock_atual FROM material WHERE id_material = 9 FOR UPDATE;` → adquire lock exclusivo na linha do material 9; valida `3 >= 2`; atualiza `stock_atual = 1`; insere o consumo. O lock mantém-se até ao fim da transação. | — |
| 3 | `SELECT pg_sleep(5);` | `BEGIN;`<br>`INSERT INTO consumo_material (18, 9, 2);` |
| 4 | — | O trigger tenta `SELECT ... FOR UPDATE` na linha do material 9 e **bloqueia** à espera que a Sessão A liberte o lock. |
| 5 | `COMMIT;` (liberta o lock) | — |
| 6 | — | Desbloqueia, lê `stock_atual = 1` e verifica `1 < 2` → `RAISE EXCEPTION` com `ERRCODE = 'check_violation'` (23514). A transação fica abortada. |
| 7 | — | `ROLLBACK;` |

**Estado final esperado:**
- `material 9`: `stock_atual = 1` (nunca negativo).
- `consumo_material`: mantém o registo do seed `(9, 9, 1)` e acrescenta apenas `(16, 9, 2)` da Sessão A.

**Porque preserva a invariante:** sem o lock, ambas as sessões leriam `stock_atual = 3` e descontariam 2, deixando o stock em `-1`. O `FOR UPDATE` serializa o acesso ao material e garante que a segunda sessão vê o valor já atualizado.

### 4.2. Conflito de sobreposição de horários no mesmo médico (`concorrencia_sobreposicao_a.sql` / `concorrencia_sobreposicao_b.sql`)

Considera-se o médico 1 sem consultas no intervalo de 22/12/2026, 10:00–11:00.

| Passo | Sessão A (ligação 1) | Sessão B (ligação 2) |
|---|---|---|
| 1 | `BEGIN;`<br>`INSERT INTO consulta (100, 1, 1, '2026-12-22 10:00', '2026-12-22 10:30', 'Marcada');` | — |
| 2 | O trigger `fn_consulta_sem_sobreposicao` executa `SELECT id_medico FROM medico WHERE id_medico = 1 FOR UPDATE;` → adquire lock exclusivo no médico 1; confirma que não há sobreposição; insere a consulta 100. | — |
| 3 | `SELECT pg_sleep(5);` | `BEGIN;`<br>`INSERT INTO consulta (101, 2, 1, '2026-12-22 10:15', '2026-12-22 10:45', 'Marcada');` |
| 4 | — | O trigger tenta `SELECT ... FOR UPDATE` no médico 1 e **bloqueia**. |
| 5 | `COMMIT;` (liberta o lock) | — |
| 6 | — | Desbloqueia; a consulta deteta a sobreposição com a consulta 100 (10:00–10:30 cruza 10:15–10:45) → `check_violation` (23514); transação abortada. |
| 7 | — | `ROLLBACK;` |

**Estado final esperado:** existe apenas a consulta 100; a consulta 101 não é inserida.

---

## 5. Instruções de execução e reposição de estado

1. **Preparar a base de dados:**
   ```sql
   SET search_path = public;
   \i CreateTables.sql
   \i InsertTables.sql
   \i Triggers.sql