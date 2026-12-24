-- =====================================================================
-- DentalCare — Componente C: VIEW, funções, procedure
-- =====================================================================

-- ---------------------------------------------------------------------
-- Funções escalares STABLE
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_total_consulta(p_id_consulta INT)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(SUM(quantidade * preco_aplicado), 0)
  FROM tratamento_realizado
  WHERE id_consulta = p_id_consulta;
$$;

CREATE OR REPLACE FUNCTION fn_total_pago_consulta(p_id_consulta INT)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(SUM(valor), 0)
  FROM pagamento
  WHERE id_consulta = p_id_consulta;
$$;

-- ---------------------------------------------------------------------
-- VIEW: resumo por consulta (total tratamentos, total pago, saldo)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_consulta_resumo AS
SELECT c.id_consulta,
       c.id_paciente,
       p.nome AS nome_paciente,
       c.id_medico,
       m.nome AS nome_medico,
       c.data_hora_inicio,
       c.data_hora_fim,
       c.estado,
       fn_total_consulta(c.id_consulta) AS total_tratamentos,
       fn_total_pago_consulta(c.id_consulta) AS total_pago,
       fn_total_consulta(c.id_consulta)
         - fn_total_pago_consulta(c.id_consulta) AS saldo
FROM consulta c
JOIN paciente p ON p.id_paciente = c.id_paciente
JOIN medico m ON m.id_medico = c.id_medico;

-- ---------------------------------------------------------------------
-- registar consumo de material com controlo de stock
-- ---------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE pr_registar_consumo(
  p_id_tratamento_realizado INT,
  p_id_material INT,
  p_quantidade INT
) LANGUAGE plpgsql AS $$
BEGIN
  IF p_quantidade IS NULL OR p_quantidade <= 0 THEN
    RAISE EXCEPTION 'Quantidade inválida: %', p_quantidade USING ERRCODE = '22023';
  END IF;
  INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
  VALUES (p_id_tratamento_realizado, p_id_material, p_quantidade);
END;
$$;


