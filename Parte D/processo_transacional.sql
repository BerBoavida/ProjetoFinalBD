-- =====================================================================
-- DentalCare — Componente D: processo transacional
-- =====================================================================

-- CASO 1 — Transação completa com COMMIT (consulta 16, Marcada → Realizada)
BEGIN;
UPDATE consulta
SET estado = 'Realizada', diagnostico = 'Restauração no dente 26'
WHERE id_consulta = 16;

INSERT INTO tratamento_realizado
  (id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado)
VALUES (19, 16, 3, 1, 60.00);

-- Trigger fn_consumo_stock desconta o stock automaticamente
INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
VALUES (19, 1, 1), (19, 2, 1);

-- Trigger fn_pagamento_valido valida limite (60 <= 60)
INSERT INTO pagamento (id_pagamento, id_consulta, id_rececionista, valor, data_pagamento)
VALUES (17, 16, 1, 60.00, '2026-12-22');
COMMIT;

SELECT * FROM vw_consulta_resumo WHERE id_consulta = 16;
-- Esperado: total_tratamentos=60, total_pago=60, saldo=0
SELECT id_material, stock_atual FROM material WHERE id_material IN (1, 2);
-- Esperado: material 1 = 108, material 2 = 20

-- CASO 2 — RN6: stock insuficiente → ROLLBACK
-- Material 9 (Gel branqueador) tem stock 3; pedir 5 deve falhar.
BEGIN;
UPDATE consulta SET estado = 'Realizada' WHERE id_consulta = 17;
INSERT INTO tratamento_realizado
  (id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado)
VALUES (20, 17, 8, 1, 180.00);
-- fn_consumo_stock: 3 < 5 → check_violation
INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
VALUES (20, 9, 5);
ROLLBACK;

SELECT estado FROM consulta WHERE id_consulta = 17;         -- Marcada
SELECT stock_atual FROM material WHERE id_material = 9;     -- 3
SELECT * FROM tratamento_realizado WHERE id_consulta = 17;  -- 0 linhas

-- CASO 3 — RN8: pagamento excede total → ROLLBACK
-- Consulta 18: tratamento de 25€; pagamento de 30€ deve falhar.
BEGIN;
UPDATE consulta SET estado = 'Realizada' WHERE id_consulta = 18;
INSERT INTO tratamento_realizado
  (id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado)
VALUES (21, 18, 1, 1, 25.00);
-- fn_pagamento_valido: 30 > 25 → check_violation
INSERT INTO pagamento (id_pagamento, id_consulta, id_rececionista, valor, data_pagamento)
VALUES (18, 18, 1, 30.00, '2026-12-22');
ROLLBACK;

SELECT * FROM tratamento_realizado WHERE id_consulta = 18;  -- 0 linhas
SELECT * FROM pagamento WHERE id_consulta = 18;             -- 0 linhas