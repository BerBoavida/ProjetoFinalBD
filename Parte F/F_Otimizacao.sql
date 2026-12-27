-- F - Otimização | Clínica dentária | PostgreSQL
-- Executar como proprietário das tabelas numa BD de TESTE, após CreateTables.sql.
-- Usar uma base de dados nova (sem índices equivalentes aos que são avaliados).
-- O enunciado da secção F pede >= 2 consultas, mas a secção 3 pede >= 3.
-- Por isso, são analisadas três consultas relevantes para o domínio.
-- Guardar os resultados reais de todos os EXPLAIN ANALYZE como evidência.

-- 1. Preparar dados sintéticos e representativos.
-- Num conjunto diminuto, o PostgreSQL pode preferir Seq Scan mesmo com índice.
-- A transação abaixo elimina no final os dados fictícios e índices experimentais.
-- NIFs, nomes, telefones e credenciais são exclusivamente fictícios.

BEGIN;

-- Desativa os triggers só durante a carga (o ROLLBACK volta a ativá-los).
ALTER TABLE public.medico DISABLE TRIGGER USER;
ALTER TABLE public.paciente DISABLE TRIGGER USER;
ALTER TABLE public.consulta DISABLE TRIGGER USER;
ALTER TABLE public.tratamento_realizado DISABLE TRIGGER USER;

INSERT INTO public.medico
(id_medico, nome, nif, telefone, username, password)
SELECT -920000 - g, 'Medico teste ' || g, (870000000 + g)::text,
       '000000000', 'opt_medico_' || g, 'HASH_FICTICIO_NAO_UTILIZAR'
FROM generate_series(1, 100) AS s(g);

INSERT INTO public.paciente (id_paciente, nome, nif, telefone)
SELECT -930000 - g, 'Paciente teste ' || g, (880000000 + g)::text, '000000000'
FROM generate_series(1, 2000) AS s(g);

-- 60 000 consultas distribuídas por médicos, pacientes e datas.
-- Para cada médico, existe no máximo uma consulta por dia.
INSERT INTO public.consulta
(id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado)
SELECT -940000 - g,
       -930001 - (((g / 100) * 37 + (g % 100) * 17) % 2000),
       -920001 - (g % 100),
       timestamp '2024-01-01 09:00' + (g / 100) * interval '1 day',
       timestamp '2024-01-01 09:30' + (g / 100) * interval '1 day',
       'Realizada'
FROM generate_series(0, 59999) AS s(g);

INSERT INTO public.tratamento
(id_tratamento, designacao, descricao, preco_referencia)
VALUES (-950001, 'Tratamento fictício A', 'Apenas para teste', 40.00),
       (-950002, 'Tratamento fictício B', 'Apenas para teste', 25.00);

-- Dois tratamentos por consulta (120 000 linhas).
INSERT INTO public.tratamento_realizado
(id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado)
SELECT -960000 - 2*g - t, -940000 - g, -950000 - t, 1,
       CASE WHEN t = 1 THEN 40.00 ELSE 25.00 END
FROM generate_series(0, 59999) AS s(g)
CROSS JOIN generate_series(1, 2) AS tipos(t);

-- Atualiza as estatísticas usadas pelo otimizador.
ANALYZE public.medico;
ANALYZE public.paciente;
ANALYZE public.consulta;
ANALYZE public.tratamento;
ANALYZE public.tratamento_realizado;

-- Remove os índices, se já existirem, para medir o "antes" (anulado pelo ROLLBACK).
DROP INDEX IF EXISTS public.idx_consulta_medico_data,
    public.idx_consulta_paciente_data, public.idx_tratamento_realizado_consulta;

-- 2. Verificar os índices existentes ANTES da alteração.
-- O PostgreSQL cria automaticamente índices para PK e UNIQUE,
-- mas não cria automaticamente índices nas colunas das chaves estrangeiras.
SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND tablename IN ('consulta', 'tratamento_realizado')
ORDER BY tablename, indexname;

-- 3. Planos ANTES da otimização.

-- CONSULTA 1: agenda de um médico num intervalo de datas.
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.id_consulta, c.id_paciente, c.data_hora_inicio, c.estado
FROM public.consulta c
WHERE c.id_medico = -920001
  AND c.data_hora_inicio >= timestamp '2025-01-01'
  AND c.data_hora_inicio < timestamp '2025-02-01'
ORDER BY c.data_hora_inicio;

-- CONSULTA 2: histórico de um paciente, do mais recente para o mais antigo.
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.id_consulta, c.data_hora_inicio, c.estado, m.nome AS medico
FROM public.consulta c
JOIN public.medico m ON m.id_medico = c.id_medico
WHERE c.id_paciente = -930001
ORDER BY c.data_hora_inicio DESC;

-- CONSULTA 3: total a pagar pelos tratamentos de uma consulta.
EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(tr.quantidade * tr.preco_aplicado) AS total_tratamentos
FROM public.tratamento_realizado tr
WHERE tr.id_consulta = -940010;

-- 4. Alterações propostas: índices B-tree.
-- Consulta 1: igualdade no médico, intervalo e ordenação pela data.
CREATE INDEX idx_consulta_medico_data
    ON public.consulta (id_medico, data_hora_inicio);

-- Consulta 2: igualdade no paciente e leitura cronológica inversa.
CREATE INDEX idx_consulta_paciente_data
    ON public.consulta (id_paciente, data_hora_inicio DESC);

-- Consulta 3: localizar rapidamente os tratamentos de uma só consulta.
CREATE INDEX idx_tratamento_realizado_consulta
    ON public.tratamento_realizado (id_consulta);

ANALYZE public.consulta;
ANALYZE public.tratamento_realizado;

-- 5. Planos DEPOIS da otimização.
-- As consultas e os parâmetros são exatamente iguais aos da secção 3.

-- CONSULTA 1 (depois)
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.id_consulta, c.id_paciente, c.data_hora_inicio, c.estado
FROM public.consulta c
WHERE c.id_medico = -920001
  AND c.data_hora_inicio >= timestamp '2025-01-01'
  AND c.data_hora_inicio < timestamp '2025-02-01'
ORDER BY c.data_hora_inicio;

-- CONSULTA 2 (depois)
EXPLAIN (ANALYZE, BUFFERS)
SELECT c.id_consulta, c.data_hora_inicio, c.estado, m.nome AS medico
FROM public.consulta c
JOIN public.medico m ON m.id_medico = c.id_medico
WHERE c.id_paciente = -930001
ORDER BY c.data_hora_inicio DESC;

-- CONSULTA 3 (depois)
EXPLAIN (ANALYZE, BUFFERS)
SELECT SUM(tr.quantidade * tr.preco_aplicado) AS total_tratamentos
FROM public.tratamento_realizado tr
WHERE tr.id_consulta = -940010;

-- 6. Medir a ocupação adicional de armazenamento (valores reais).
SELECT indexrelname AS indice,
       pg_size_pretty(pg_relation_size(indexrelid)) AS tamanho
FROM pg_stat_user_indexes
WHERE schemaname = 'public'
  AND indexrelname IN ('idx_consulta_medico_data',
                      'idx_consulta_paciente_data',
                      'idx_tratamento_realizado_consulta')
ORDER BY indexrelname;

-- 7. Interpretação dos planos (expectativas a confirmar por execução).
-- Seq Scan: lê a tabela e testa o filtro sobre cada linha.
-- Index Scan: utiliza a estrutura do índice para localizar linhas relevantes.
-- Bitmap Index Scan + Bitmap Heap Scan: localiza referências via índice e
-- agrupa o acesso às páginas da tabela; pode exigir Sort separado.
-- Sort: ordena as linhas; os índices compostos podem evitar este passo.
-- Nested Loop / Hash Join: estratégias de junção, usadas na consulta 2.
-- Aggregate: calcula o SUM das linhas encontradas na consulta 3.
-- Rows Removed by Filter: linhas lidas mas descartadas pelo filtro.
-- actual time / rows / loops: tempo real, número de linhas e repetições.
-- Buffers shared hit/read: páginas em cache / páginas lidas para a cache;
-- read não prova necessariamente leitura física do disco.
-- Execution Time e Planning Time são medidos em ms.

-- Consulta 1: o índice composto permite restringir o médico e o intervalo
-- de datas, podendo fornecer a ordenação diretamente.
-- Consulta 2: o índice restringe o paciente e pode evitar Sort, mantendo
-- a junção com a tabela medico (cuja PK já é indexada).
-- Consulta 3: o índice sobre a FK restringe as linhas antes do Aggregate.
-- A consulta deve devolver 65,00 para a consulta fictícia -940010.

-- Resultados obtidos nos testes realizados em 27/12/2026:
--
-- Consulta | Antes (ms) | Depois (ms) | Redução
-- Q1       | 7.145      | 0.205       | 97.13%
-- Q2       | 5.949      | 0.302       | 94.92%
-- Q3       | 11.018     | 0.115       | 98.96%
--
-- Q1: Seq Scan -> Bitmap Index Scan + Bitmap Heap Scan
-- Q2: Seq Scan -> Bitmap Index Scan + Bitmap Heap Scan
-- Q3: Seq Scan -> Index Scan
--
-- Os tempos correspondem às execuções observadas no DBeaver
-- e podem variar entre diferentes execuções.

-- 8. Benefícios e trade-offs.
-- Leituras seletivas: menos páginas/linhas analisadas, potencialmente
-- reduzindo o tempo das consultas e o trabalho de ordenação.
-- Escritas: INSERT, DELETE e UPDATE de colunas indexadas têm custos extra.
-- Armazenamento: os três índices ocupam espaço (medido na secção 6).
-- Seletividade: se a consulta devolver grande parte da tabela ou a tabela
-- for pequena, o otimizador pode escolher Seq Scan; não forçar o índice.
-- Manutenção: ANALYZE mantém estatísticas; VACUUM/autovacuum limpa
-- entradas mortas; monitorizar crescimento, uso e necessidade dos índices.
-- Em produção, verificar se o ganho em leituras justifica o custo de escrita.

-- 9. Limpeza: retirar todos os dados fictícios e índices experimentais.
ROLLBACK;

-- 10. Aplicar os índices definitivos à base de dados real.
-- A partir daqui permanecem APENAS os índices, sem os dados de teste.
-- Para repetir a comparação antes/depois, usar novamente uma BD de teste
-- criada com CreateTables.sql e sem os três índices.
CREATE INDEX IF NOT EXISTS idx_consulta_medico_data
    ON public.consulta (id_medico, data_hora_inicio);
CREATE INDEX IF NOT EXISTS idx_consulta_paciente_data
    ON public.consulta (id_paciente, data_hora_inicio DESC);
CREATE INDEX IF NOT EXISTS idx_tratamento_realizado_consulta
    ON public.tratamento_realizado (id_consulta);

ANALYZE public.consulta;
ANALYZE public.tratamento_realizado;
