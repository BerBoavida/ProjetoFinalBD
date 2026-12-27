-- E - Segurança | Clínica dentária | PostgreSQL
-- Executar UMA vez, como postgres (ou proprietário e superutilizador),
-- numa base de dados de desenvolvimento, depois de CreateTables.sql.
-- Este script assume as tabelas no esquema public.


BEGIN;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinica_administrador') THEN
    CREATE ROLE clinica_administrador NOLOGIN;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinica_recepcionista') THEN
    CREATE ROLE clinica_recepcionista NOLOGIN;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'clinica_medico') THEN
    CREATE ROLE clinica_medico NOLOGIN;
  END IF;
END $$;

-- 1. Princípio do menor privilégio: negar acesso implícito às tabelas.
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON TABLE
    public.administrador, public.paciente, public.medico,
    public.rececionista, public.consulta, public.tratamento,
    public.tratamento_realizado, public.material,
    public.consumo_material, public.pagamento
FROM PUBLIC;

GRANT USAGE ON SCHEMA public TO
    clinica_administrador, clinica_recepcionista, clinica_medico;

-- ADMINISTRADOR: gerir funcionários, catálogo, stock e estatísticas.
-- A leitura de passwords (que devem ser hashes) não é necessária.
-- Sem DELETE: as contas são desativadas (RN11).
GRANT SELECT (id_administrador, nome, nif, telefone, email, username, ativo),
      INSERT, UPDATE ON public.administrador TO clinica_administrador;
GRANT SELECT (id_medico, nome, nif, telefone, email, username, ativo),
      INSERT, UPDATE ON public.medico TO clinica_administrador;
GRANT SELECT (id_rececionista, nome, nif, telefone, email, username, ativo),
      INSERT, UPDATE ON public.rececionista TO clinica_administrador;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.tratamento, public.material
TO clinica_administrador;
GRANT SELECT (id_consulta, id_medico, data_hora_inicio, data_hora_fim, estado)
ON public.consulta TO clinica_administrador;

-- RECECIONISTA: dados administrativos, agenda e pagamentos.
-- Não pode ler/escrever diagnóstico nem observações, nem gerir contas.
GRANT SELECT, INSERT, UPDATE ON public.paciente TO clinica_recepcionista;
GRANT SELECT (id_medico, nome, ativo) ON public.medico TO clinica_recepcionista;
GRANT SELECT (id_consulta, id_paciente, id_medico, data_hora_inicio,
              data_hora_fim, estado),
      INSERT (id_consulta, id_paciente, id_medico, data_hora_inicio,
              data_hora_fim, estado),
      UPDATE (id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado)
ON public.consulta TO clinica_recepcionista;
GRANT SELECT, INSERT ON public.pagamento TO clinica_recepcionista;

-- MÉDICO: histórico dos pacientes acompanhados, diagnóstico e tratamentos.
-- Sem permissões para gerir consultas de outros médicos ou alterar stock.
GRANT SELECT ON public.paciente, public.consulta, public.tratamento,
      public.tratamento_realizado, public.consumo_material, public.material
TO clinica_medico;
GRANT SELECT (id_medico, nome, ativo) ON public.medico TO clinica_medico;
GRANT UPDATE (estado, diagnostico, observacoes)
ON public.consulta TO clinica_medico;
GRANT INSERT ON public.tratamento_realizado, public.consumo_material
TO clinica_medico;

-- 2. Identificar o médico pela conta PostgreSQL individual.
-- O nome da conta LOGIN deve corresponder a medico.username.
-- session_user identifica a sessão autenticada, mesmo com SET ROLE.
-- SECURITY DEFINER permite a leitura interna sem expor credenciais
-- nem causar recursão nas políticas RLS; funções pertencem ao proprietário.
CREATE OR REPLACE FUNCTION public.clinica_medico_id()
RETURNS int
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT id_medico FROM public.medico
    WHERE username = session_user::text AND ativo = true;
$$;

CREATE OR REPLACE FUNCTION public.clinica_paciente_acompanhado(p_id_paciente int)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.consulta c
        WHERE c.id_paciente = p_id_paciente
          AND c.id_medico = public.clinica_medico_id()
    );
$$;

REVOKE ALL ON FUNCTION public.clinica_medico_id() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.clinica_paciente_acompanhado(int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.clinica_medico_id(),
    public.clinica_paciente_acompanhado(int) TO clinica_medico;

-- 3. Row Level Security (RLS): RN9, RN12, RN13 e RN14.
-- O rececionista vê as linhas, mas apenas as colunas autorizadas acima.
ALTER TABLE public.paciente ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.consulta ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tratamento_realizado ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.consumo_material ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS paciente_rececao ON public.paciente;
CREATE POLICY paciente_rececao ON public.paciente
FOR ALL TO clinica_recepcionista USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS paciente_medico ON public.paciente;
CREATE POLICY paciente_medico ON public.paciente
FOR SELECT TO clinica_medico
USING (public.clinica_paciente_acompanhado(id_paciente));

DROP POLICY IF EXISTS consulta_admin ON public.consulta;
CREATE POLICY consulta_admin ON public.consulta
FOR SELECT TO clinica_administrador USING (true);

DROP POLICY IF EXISTS consulta_rececao ON public.consulta;
CREATE POLICY consulta_rececao ON public.consulta
FOR ALL TO clinica_recepcionista USING (true) WITH CHECK (true);

-- Um médico pode ler o histórico integral de um paciente acompanhado.
-- Apenas pode modificar as suas próprias consultas.
DROP POLICY IF EXISTS consulta_medico_leitura ON public.consulta;
CREATE POLICY consulta_medico_leitura ON public.consulta
FOR SELECT TO clinica_medico
USING (public.clinica_paciente_acompanhado(id_paciente));

DROP POLICY IF EXISTS consulta_medico_escrita ON public.consulta;
CREATE POLICY consulta_medico_escrita ON public.consulta
FOR UPDATE TO clinica_medico
USING (id_medico = public.clinica_medico_id())
WITH CHECK (id_medico = public.clinica_medico_id());

DROP POLICY IF EXISTS tratamento_medico_leitura ON public.tratamento_realizado;
CREATE POLICY tratamento_medico_leitura ON public.tratamento_realizado
FOR SELECT TO clinica_medico
USING (EXISTS (
    SELECT 1 FROM public.consulta c
    WHERE c.id_consulta = tratamento_realizado.id_consulta
));

DROP POLICY IF EXISTS tratamento_medico_insercao ON public.tratamento_realizado;
CREATE POLICY tratamento_medico_insercao ON public.tratamento_realizado
FOR INSERT TO clinica_medico
WITH CHECK (EXISTS (
    SELECT 1 FROM public.consulta c
    WHERE c.id_consulta = tratamento_realizado.id_consulta
      AND c.id_medico = public.clinica_medico_id()
      AND c.estado = 'Realizada'
));

DROP POLICY IF EXISTS consumo_medico_leitura ON public.consumo_material;
CREATE POLICY consumo_medico_leitura ON public.consumo_material
FOR SELECT TO clinica_medico
USING (EXISTS (
    SELECT 1 FROM public.tratamento_realizado tr
    WHERE tr.id_tratamento_realizado = consumo_material.id_tratamento_realizado
));

DROP POLICY IF EXISTS consumo_medico_insercao ON public.consumo_material;
CREATE POLICY consumo_medico_insercao ON public.consumo_material
FOR INSERT TO clinica_medico
WITH CHECK (EXISTS (
    SELECT 1 FROM public.tratamento_realizado tr
    JOIN public.consulta c ON c.id_consulta = tr.id_consulta
    WHERE tr.id_tratamento_realizado = consumo_material.id_tratamento_realizado
      AND c.id_medico = public.clinica_medico_id()
      AND c.estado = 'Realizada'
));

COMMIT;

-- Em produção, o DBA cria logins individuais e atribui UM perfil a cada:
-- CREATE ROLE dentista_ana LOGIN;
-- GRANT clinica_medico TO dentista_ana;
-- O username em medico deve ser 'dentista_ana'; definir password fora do Git.
-- Também se criam logins de receção/admin com os grupos correspondentes.
-- Idealmente revogar LOGIN ou membership ao desativar funcionários.
-- Administradores gerem contas da aplicação, mas não são superutilizadores.
-- A atribuição dos papéis PostgreSQL cabe ao DBA: evita auto-escalada.
-- Não usar uma conta partilhada/proprietária na aplicação para contornar RLS.
-- Se existirem triggers para RN6/RN8, devem executar com permissões seguras
-- para validar stock/pagamentos, sem conceder acesso clínico ou UPDATE de
-- material diretamente à receção/médico. CreateTables.sql não os inclui.

-- 4. Testes controlados (executar como superutilizador).
-- Roles e dados fictícios ficam dentro da transação e são revertidos.
BEGIN;

CREATE ROLE teste_medico_e NOLOGIN;
CREATE ROLE teste_recepcionista_e NOLOGIN;
CREATE ROLE teste_admin_e NOLOGIN;
GRANT clinica_medico TO teste_medico_e;
GRANT clinica_recepcionista TO teste_recepcionista_e;
GRANT clinica_administrador TO teste_admin_e;

INSERT INTO public.medico
(id_medico, nome, nif, telefone, username, password)
VALUES
(-910001, 'Medico A (teste)', '891000001', '000000000',
 'teste_medico_e', 'HASH_FICTICIO_NAO_UTILIZAR'),
(-910002, 'Medico B (teste)', '891000002', '000000000',
 'outro_medico_e', 'HASH_FICTICIO_NAO_UTILIZAR');

INSERT INTO public.paciente (id_paciente, nome, nif, telefone)
VALUES (-910001, 'Paciente A (teste)', '892000001', '000000000'),
       (-910002, 'Paciente B (teste)', '892000002', '000000000');

INSERT INTO public.consulta
(id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim,
 estado, diagnostico)
VALUES
(-910001, -910001, -910001, '2026-01-01 09:00', '2026-01-01 10:00',
 'Realizada', 'Diagnóstico fictício A'),
(-910002, -910002, -910002, '2026-01-01 09:00', '2026-01-01 10:00',
 'Realizada', 'Diagnóstico fictício B'),
(-910003, -910001, -910002, '2026-01-01 11:00', '2026-01-01 12:00',
 'Realizada', 'Histórico fictício A');

SET SESSION AUTHORIZATION teste_recepcionista_e;

-- Permitido: consulta da agenda e atualização de contactos.
SELECT id_consulta, id_paciente, estado FROM public.consulta
WHERE id_consulta IN (-910001, -910002);
UPDATE public.paciente SET telefone = '911111111' WHERE id_paciente = -910001;

-- Recusado: diagnóstico (42501 = insufficient_privilege).
DO $$
BEGIN
    PERFORM diagnostico FROM public.consulta WHERE id_consulta = -910001;
    RAISE EXCEPTION 'FALHA: acesso clínico pela receção';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'OK: diagnóstico recusado à receção';
END $$;

RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION teste_medico_e;

-- Esperado: paciente A e consultas -910001/-910003; nunca paciente B.
SELECT id_paciente, nome FROM public.paciente
WHERE id_paciente IN (-910001, -910002);
SELECT id_consulta, diagnostico FROM public.consulta
WHERE id_consulta IN (-910001, -910002, -910003) ORDER BY id_consulta;

DO $$
DECLARE n int;
BEGIN
    SELECT count(*) INTO n FROM public.consulta
    WHERE id_consulta IN (-910001, -910002, -910003);
    IF n <> 2 THEN RAISE EXCEPTION 'FALHA: histórico RLS'; END IF;
    IF EXISTS (SELECT 1 FROM public.paciente WHERE id_paciente = -910002)
       THEN RAISE EXCEPTION 'FALHA: paciente não acompanhado visível'; END IF;
    UPDATE public.consulta SET diagnostico = 'Diagnóstico atualizado'
    WHERE id_consulta = -910001;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 1 THEN RAISE EXCEPTION 'FALHA: consulta própria'; END IF;
    UPDATE public.consulta SET diagnostico = 'Alteração indevida'
    WHERE id_consulta = -910003;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 0 THEN RAISE EXCEPTION 'FALHA: consulta de outro médico'; END IF;
    RAISE NOTICE 'OK: RLS permite histórico e recusa alteração alheia';
END $$;

DO $$
BEGIN
    PERFORM valor FROM public.pagamento;
    RAISE EXCEPTION 'FALHA: acesso do médico aos pagamentos';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'OK: pagamentos recusados ao médico';
END $$;

RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION teste_admin_e;

-- Permitido: estatística sem diagnóstico.
SELECT id_medico, count(*) AS total_consultas
FROM public.consulta GROUP BY id_medico;

DO $$
BEGIN
    PERFORM diagnostico FROM public.consulta;
    RAISE EXCEPTION 'FALHA: acesso clínico pelo administrador';
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'OK: diagnóstico recusado ao administrador';
END $$;

RESET SESSION AUTHORIZATION;
ROLLBACK;

-- 5. SQL injection: exemplo isolado, sem dados reais.
-- A concatenação de texto não distingue dados de comandos SQL.
BEGIN;
CREATE TEMP TABLE demo_injection_e (nome text);
INSERT INTO demo_injection_e VALUES ('Ana'), ('Bruno');

DO $$
DECLARE
    entrada text := ''' OR ''1''=''1';
    total_inseguro int;
    total_seguro int;
BEGIN
    -- INSEGURO: produz WHERE nome = '' OR '1'='1' e encontra todas as linhas.
    EXECUTE 'SELECT count(*) FROM pg_temp.demo_injection_e WHERE nome = '''
            || entrada || '''' INTO total_inseguro;

    -- SEGURO: $1 é um parâmetro, não é uma parte da sintaxe SQL.
    EXECUTE 'SELECT count(*) FROM pg_temp.demo_injection_e WHERE nome = $1'
        INTO total_seguro USING entrada;

    RAISE NOTICE 'Inseguro: % linhas; parametrizado: % linhas',
        total_inseguro, total_seguro;
    IF total_inseguro <> 2 OR total_seguro <> 0 THEN
        RAISE EXCEPTION 'FALHA no teste de SQL injection';
    END IF;
END $$;
ROLLBACK;
-- Na aplicação usar sempre parâmetros do driver (ex.: placeholders),
-- nunca concatenar entradas do utilizador. Menor privilégio reduz o impacto.
