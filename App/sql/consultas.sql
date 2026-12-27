-- =====================================================================
-- DentalCare — Componente C: consultas
-- =====================================================================

-- JOIN + agregação
-- Objetivo: por médico, nº de consultas realizadas e total dos tratamentos realizados.
SELECT m.id_medico,
       m.nome,
       COUNT(DISTINCT c.id_consulta) AS n_consultas_realizadas,
       COALESCE(SUM(tr.quantidade * tr.preco_aplicado), 0) AS total_tratamentos
FROM medico m
LEFT JOIN consulta c
       ON c.id_medico = m.id_medico
      AND c.estado = 'Realizada'
LEFT JOIN tratamento_realizado tr
       ON tr.id_consulta = c.id_consulta
GROUP BY m.id_medico, m.nome
ORDER BY total_tratamentos DESC, m.nome;

-- Subconsulta (comparação com média)
-- Objetivo: pacientes com nº de consultas realizadas acima da média dos pacientes.
SELECT p.id_paciente,
       p.nome,
       COUNT(c.id_consulta) AS n_realizadas
FROM paciente p
JOIN consulta c
  ON c.id_paciente = p.id_paciente
 AND c.estado = 'Realizada'
GROUP BY p.id_paciente, p.nome
HAVING COUNT(c.id_consulta) > (
  SELECT AVG(n)
  FROM (
    SELECT COUNT(*) AS n
    FROM consulta
    WHERE estado = 'Realizada'
    GROUP BY id_paciente
  ) sub
)
ORDER BY n_realizadas DESC, p.nome;

-- Operação de conjuntos: EXCEPT
-- Objetivo: materiais que nunca foram consumidos.
SELECT id_material
FROM material
EXCEPT
SELECT id_material
FROM consumo_material
ORDER BY id_material;

-- Operação de conjuntos: INTERSECT
-- Objetivo: pacientes com pelo menos uma consulta realizada e uma cancelada.
SELECT id_paciente FROM consulta WHERE estado = 'Realizada'
INTERSECT
SELECT id_paciente FROM consulta WHERE estado = 'Cancelada'
ORDER BY id_paciente;

-- Operação de conjuntos: UNION
-- Objetivo: lista de contactos (nome, email) de médicos e rececionistas ativos.
SELECT 'medico' AS tipo, nome, email FROM medico WHERE ativo
UNION
SELECT 'rececionista', nome, email FROM rececionista WHERE ativo
ORDER BY tipo, nome;

-- CTE (não recursiva)
-- Objetivo: Top 3 médicos por total de tratamentos realizados.
WITH totais AS (
  SELECT m.id_medico,
         m.nome,
         COALESCE(SUM(tr.quantidade * tr.preco_aplicado), 0) AS total
  FROM medico m
  LEFT JOIN consulta c
         ON c.id_medico = m.id_medico
        AND c.estado = 'Realizada'
  LEFT JOIN tratamento_realizado tr
         ON tr.id_consulta = c.id_consulta
  GROUP BY m.id_medico, m.nome
)
SELECT id_medico, nome, total
FROM totais
ORDER BY total DESC, nome
LIMIT 3;

-- CTE recursiva (opcional, demonstração)
-- Objetivo: dias de novembro de 2026 com nº de consultas, incluindo dias sem consultas.
WITH RECURSIVE dias AS (
  SELECT DATE '2026-11-01' AS dia
  UNION ALL
  SELECT (dia + INTERVAL '1 day')::date
  FROM dias
  WHERE dia < DATE '2026-11-30'
)
SELECT d.dia,
       COUNT(c.id_consulta) AS n_consultas
FROM dias d
LEFT JOIN consulta c
       ON c.data_hora_inicio::date = d.dia
GROUP BY d.dia
ORDER BY d.dia;

-- Window function (opcional, avançada)
-- Objetivo: ranking de médicos por total de tratamentos realizados.
SELECT m.nome,
       SUM(tr.quantidade * tr.preco_aplicado) AS total,
       RANK() OVER (ORDER BY SUM(tr.quantidade * tr.preco_aplicado) DESC) AS posicao
FROM medico m
JOIN consulta c
  ON c.id_medico = m.id_medico
 AND c.estado = 'Realizada'
JOIN tratamento_realizado tr
  ON tr.id_consulta = c.id_consulta
GROUP BY m.id_medico, m.nome
ORDER BY posicao;