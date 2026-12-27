-- Sessão A — correr primeiro 
-- Cenário: duas sessões a consumir o mesmo material (id 9, stock 3)
BEGIN;
INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
VALUES (16, 9, 2);
-- fn_consumo_stock faz SELECT ... FOR UPDATE no material 9 → lock exclusivo
-- stock 3→1; lock fica retido até COMMIT
SELECT pg_sleep(5);   -- dar tempo à Sessão B tentar
COMMIT;

SELECT stock_atual FROM material WHERE id_material = 9;  


