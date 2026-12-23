-- =====================================================================
-- DentalCare — Componente C: VIEW, funções, procedure e triggers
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
)
LANGUAGE plpgsql
AS $$
DECLARE
  v_stock_atual INT;
BEGIN
  IF p_quantidade IS NULL OR p_quantidade <= 0 THEN
    RAISE EXCEPTION 'Quantidade inválida: %', p_quantidade
      USING ERRCODE = '22023';
  END IF;

  SELECT stock_atual INTO v_stock_atual
  FROM material
  WHERE id_material = p_id_material
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Material % não existe', p_id_material
      USING ERRCODE = '23503';
  END IF;

  IF v_stock_atual < p_quantidade THEN
    RAISE EXCEPTION 'Stock insuficiente para o material %: disponível %, pedido %',
      p_id_material, v_stock_atual, p_quantidade
      USING ERRCODE = '23514';
  END IF;

  UPDATE material
  SET stock_atual = stock_atual - p_quantidade
  WHERE id_material = p_id_material;

  INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade)
  VALUES (p_id_tratamento_realizado, p_id_material, p_quantidade)
  ON CONFLICT (id_tratamento_realizado, id_material)
  DO UPDATE SET quantidade = consumo_material.quantidade + EXCLUDED.quantidade;
END;
$$;

-- ---------------------------------------------------------------------
-- Trigger 1: só permitir tratamentos realizados em consultas 'Realizada'
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_check_consulta_realizada()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_estado VARCHAR(20);
BEGIN
  SELECT estado INTO v_estado
  FROM consulta
  WHERE id_consulta = NEW.id_consulta;

  IF v_estado IS NULL THEN
    RAISE EXCEPTION 'Consulta % não existe', NEW.id_consulta
      USING ERRCODE = '23503';
  END IF;

  IF v_estado <> 'Realizada' THEN
    RAISE EXCEPTION 'Só é permitido registar tratamentos em consultas realizadas (consulta % está %)',
      NEW.id_consulta, v_estado
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tratamento_realizado_consulta ON tratamento_realizado;
CREATE TRIGGER trg_tratamento_realizado_consulta
BEFORE INSERT OR UPDATE ON tratamento_realizado
FOR EACH ROW EXECUTE FUNCTION fn_check_consulta_realizada();

-- ---------------------------------------------------------------------
-- Trigger 2: só permitir consumo em consultas 'Realizada'
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_check_consumo_consulta_realizada()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_estado VARCHAR(20);
BEGIN
  SELECT c.estado INTO v_estado
  FROM tratamento_realizado tr
  JOIN consulta c ON c.id_consulta = tr.id_consulta
  WHERE tr.id_tratamento_realizado = NEW.id_tratamento_realizado;

  IF v_estado IS NULL THEN
    RAISE EXCEPTION 'Tratamento realizado % não existe', NEW.id_tratamento_realizado
      USING ERRCODE = '23503';
  END IF;

  IF v_estado <> 'Realizada' THEN
    RAISE EXCEPTION 'Só é permitido consumir materiais em consultas realizadas';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_consumo_material_consulta ON consumo_material;
CREATE TRIGGER trg_consumo_material_consulta
BEFORE INSERT OR UPDATE ON consumo_material
FOR EACH ROW EXECUTE FUNCTION fn_check_consumo_consulta_realizada();

-- ---------------------------------------------------------------------
-- Trigger 3: soma dos pagamentos não pode exceder total dos tratamentos
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_check_pagamento_limite()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  v_total_trat NUMERIC(10,2);
  v_total_pago NUMERIC(10,2);
BEGIN
  SELECT COALESCE(SUM(quantidade * preco_aplicado), 0)
  INTO v_total_trat
  FROM tratamento_realizado
  WHERE id_consulta = NEW.id_consulta;

  SELECT COALESCE(SUM(valor), 0)
  INTO v_total_pago
  FROM pagamento
  WHERE id_consulta = NEW.id_consulta
    AND id_pagamento <> NEW.id_pagamento;

  IF v_total_pago + NEW.valor > v_total_trat THEN
    RAISE EXCEPTION 'Soma dos pagamentos (%) excede o total dos tratamentos (%) da consulta %',
      v_total_pago + NEW.valor, v_total_trat, NEW.id_consulta
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_pagamento_limite ON pagamento;
CREATE TRIGGER trg_pagamento_limite
BEFORE INSERT OR UPDATE ON pagamento
FOR EACH ROW EXECUTE FUNCTION fn_check_pagamento_limite();

-- ---------------------------------------------------------------------
-- Trigger 4: impedir consultas sobrepostas do mesmo médico
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_check_consulta_sobreposicao()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM consulta c
    WHERE c.id_medico = NEW.id_medico
      AND c.id_consulta <> COALESCE(NEW.id_consulta, -1)
      AND c.estado <> 'Cancelada'
      AND tsrange(c.data_hora_inicio, c.data_hora_fim)
          && tsrange(NEW.data_hora_inicio, NEW.data_hora_fim)
  ) THEN
    RAISE EXCEPTION 'Médico % já tem consulta sobreposta no intervalo % - %',
      NEW.id_medico, NEW.data_hora_inicio, NEW.data_hora_fim
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_consulta_sobreposicao ON consulta;
CREATE TRIGGER trg_consulta_sobreposicao
BEFORE INSERT OR UPDATE ON consulta
FOR EACH ROW EXECUTE FUNCTION fn_check_consulta_sobreposicao();