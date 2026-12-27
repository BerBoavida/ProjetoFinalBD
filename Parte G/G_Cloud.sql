-- G - Cloud | Clínica dentária | PostgreSQL (Neon)
-- Executar como neondb_owner.
-- Requer as tabelas e os três perfis previamente criados.
-- Configuração das permissões e políticas de segurança.


BEGIN;
-- Criar os três perfis de acesso.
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

SELECT grantee, table_name, privilege_type
FROM information_schema.role_table_grants
WHERE grantee IN (
    'clinica_administrador',
    'clinica_recepcionista',
    'clinica_medico'
)
ORDER BY grantee, table_name;

SELECT tablename, policyname, roles, cmd
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, policyname;

-- Criar contas individuais para cada perfil
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'admin_cloud') THEN
    CREATE ROLE admin_cloud LOGIN;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rececao_cloud') THEN
    CREATE ROLE rececao_cloud LOGIN;
  END IF;
END $$;


-- Associar cada conta ao respetivo perfil
GRANT clinica_administrador TO admin_cloud;
GRANT clinica_recepcionista TO rececao_cloud;


SELECT rolname, rolcanlogin
FROM pg_roles
WHERE rolname LIKE 'clinica_%'
   OR rolname IN (
       'admin_cloud',
       'rececao_cloud',
       'medico_cloud'
   )
ORDER BY rolname;


SELECT id_medico, nome, username
FROM medico;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'mandrade') THEN
    CREATE ROLE mandrade LOGIN;
  END IF;
END $$;

GRANT clinica_medico TO mandrade;


-- 4. Definir as passwords individualmente, fora deste ficheiro.
-- Nunca guardar passwords ou credenciais no GitHub.

-- 5. Testar a ligação remota de cada utilizador.
-- SELECT current_database(), session_user, current_user;

-- ADMINISTRADOR (admin_cloud)
-- SELECT * FROM tratamento;          -- Permitido
-- SELECT diagnostico FROM consulta;  -- Recusado

-- RECECIONISTA (rececao_cloud)
-- SELECT * FROM paciente;            -- Permitido
-- SELECT * FROM pagamento;           -- Permitido
-- SELECT diagnostico FROM consulta;  -- Recusado

-- MÉDICO (mandrade)
-- SELECT session_user, public.clinica_medico_id();
-- SELECT * FROM paciente;
-- SELECT * FROM consulta;
-- SELECT * FROM pagamento;           -- Recusado

-- Testar alteração de uma consulta de outro médico.
-- BEGIN;
-- UPDATE consulta
-- SET observacoes = 'Teste de segurança'
-- WHERE id_consulta = 13;
-- ROLLBACK;

-- Resultados obtidos em 27/12/2026:
-- Administrador: acesso ao catálogo, sem acesso a diagnósticos.
-- Rececionista: acesso aos 10 pacientes e aos pagamentos.
-- Médico: acesso a 3 pacientes e 6 consultas autorizadas.
-- Alteração de consulta alheia: 0 linhas afetadas.
-- As 10 políticas RLS foram verificadas na Neon.