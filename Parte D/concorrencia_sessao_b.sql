-- Sessão B — correr durante o pg_sleep(5) da Sessão A
BEGIN;
INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
VALUES (18, 9, 2);
-- fn_consumo_stock tenta SELECT ... FOR UPDATE no material 9 → BLOQUEIA
-- Quando A faz COMMIT, B desbloqueia e vê stock=1 < 2 → check_violation
ROLLBACK;

SELECT stock_atual FROM material WHERE id_material = 9; 