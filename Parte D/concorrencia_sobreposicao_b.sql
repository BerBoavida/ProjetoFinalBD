-- Sessão B — durante o pg_sleep(5) de A
BEGIN;
INSERT INTO consulta
  (id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado)
VALUES (101, 2, 1, '2026-12-22 10:15', '2026-12-22 10:45', 'Marcada');
-- Bloqueia no médico 1; quando A faz COMMIT, vê sobreposição → check_violation
ROLLBACK;