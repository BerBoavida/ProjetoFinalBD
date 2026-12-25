-- Cenário 2: duas sessões a marcar consultas sobrepostas para o mesmo médico
BEGIN;
INSERT INTO consulta
  (id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado)
VALUES (100, 1, 1, '2026-12-22 10:00', '2026-12-22 10:30', 'Marcada');
-- fn_consulta_sem_sobreposicao faz SELECT ... FOR UPDATE no médico 1
SELECT pg_sleep(5);
COMMIT;
