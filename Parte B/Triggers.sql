--RN1: um médico não pode ter consultas com horários
--sobrepostos

create or replace function fn_consulta_sem_sobreposicao()
returns trigger
language plpgsql
security definer
SET search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
declare
	v_id int;
begin 
	if new.estado = 'Cancelada' then
		return new;
	end if;

	select id_medico into v_id 
	from medico
	where id_medico = new.id_medico
	for update;
	
	if exists(
		select 1 from consulta c 
		where c.id_medico = new.id_medico
		and c.id_consulta <> new.id_consulta
		and c.estado <> 'Cancelada'
		and c.data_hora_inicio < new.data_hora_fim
		and c.data_hora_fim > new.data_hora_inicio
	) then 
		raise exception 'RN1: o médico % já tem uma consulta nesse horário',new.id_medico
		using ERRCODE = 'check_violation';
	end if;
	
	return new; 
end;
$$;

drop trigger if exists trg_consulta_sem_sobreposicao on consulta; 
create trigger trg_consulta_sem_sobreposicao 
	before insert or update on consulta 
	for each row execute function fn_consulta_sem_sobreposicao();

-- RN4 e RN9: ao mudar o estado de uma consulta, não se pode
-- perder a coerência com os tratamentos e pagamentos

create or replace function fn_consulta_estado()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
begin
	if new.estado <> 'Realizada'
	and 
	exists(select 1 from tratamento_realizado where id_consulta = new.id_consulta) then
		raise exception 'RN4: a consulta % tem tratamentos realizados, por isso tem de ficar "Realizada"', new.id_consulta
	 	using errcode = 'check_violation';
	end if;

	if new.estado = 'Cancelada'
	and
	exists (select 1 from pagamento where id_consulta = new.id_consulta) then
		raise exception 'RN9: a consulta % já tem pagamentos, 
						 não pode ser cancelada', new.id_consulta
		using errcode = 'check_violation';
	end if;
	
	return new;

end;
$$;

drop trigger if exists trg_consulta_estado on consulta; 
create trigger trg_consulta_estado 
	before update of estado on consulta 
	for each row execute function fn_consulta_estado();

-- RN4: só se registam tratamentos em consultas com estado "Realizada"

create or replace function fn_tratamento_consulta_realizada()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
declare
	v_estado varchar(20);
begin
	select estado into v_estado from consulta
	where id_consulta = new.id_consulta
	for update;
	
	if v_estado <> 'Realizada' then
		raise exception 'RN4: a consulta % já está "% e só se registam tratamentos em consultas "Realizadas"', new.id_consulta,v_estado
		using errcode = 'check_violation';
	end if;
	
	return new;
		
end;
$$;

drop trigger if exists trg_tratamento_consulta_realizada on tratamento_realizado;
create trigger trg_tratamento_consulta_realizada 
	before insert or update of id_consulta on tratamento_realizado 
	for each row execute function fn_tratamento_consulta_realizada();

-- RN6: registar um consumo desconta o stock 
-- se não houver stock suficiente, o registo é recusado
-- apagar/alterar um consumo repõe stock

create or replace function fn_consumo_stock() 
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
declare
	v_stock int;
begin
	if TG_OP in ('UPDATE','DELETE') then
		update material
		set stock_atual = stock_atual + old.quantidade
		where id_material = old.id_material;
	end if;

	if TG_OP in ('INSERT','UPDATE') then
		select stock_atual into v_stock
		from material
		where id_material = new.id_material
		for update;
	
		if v_stock < new.quantidade then
			raise exception 'RN6: stock insuficiente do material % (disponivel: %, pedido: %)',
			new.id_material, v_stock, new.quantidade
			using errcode = 'check_violation';
		end if;
		
		update material
		set stock_atual = stock_atual - new.quantidade
		where id_material = new.id_material;
	end if;
		
	if TG_OP = 'DELETE' then 
		return old;
	end if;
	
	return new;
end;
$$;

drop trigger if exists trg_consumo_stock on consumo_material;
create trigger trg_consumo_stock
	before insert or update or delete on consumo_material
	for each row execute function fn_consumo_stock();

-- RN8: a soma dos pagamentos de uma consulta não excede o total
-- dos tratamentos realizados (quantidade x preco_aplicado)
-- RN9: não se registam pagamentos em consultas canceladas

create or replace function fn_pagamento_valido()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
declare
	v_estado varchar(20);
	v_total numeric;
	v_pago numeric;
begin
	select estado into v_estado
	from consulta
	where id_consulta = new.id_consulta
	for update;
	
	if v_estado = 'Cancelada' then
		raise exception 'RN9: a consulta % está cancelada e não aceita pagamentos', new.id_consulta
		using errcode = 'check_violation';
	end if;
	
	select coalesce(sum(quantidade * preco_aplicado),0) into v_total
	from tratamento_realizado
	where id_consulta = new.id_consulta;
	
	select coalesce(sum(valor),0) into v_pago
	from pagamento
	where id_consulta = new.id_consulta
		and id_pagamento <> new.id_pagamento;
	
	if v_pago + new.valor > v_total then
		raise exception 'RN8: pagamento excede o valor em dívida da consulta % (total: %, já pago: %, novo: %)',
			new.id_consulta, v_total, v_pago, new.valor
		using errcode = 'check_violation';
	
	end if;
	
	return new;
end;
$$;

drop trigger if exists trg_pagamento_valido on pagamento;
create trigger trg_pagamento_valido 
	before insert or update on pagamento 
	for each row execute function fn_pagamento_valido();

-- RN10: o NIF é único entre pacientes, médicos, receionista e administradores

create or replace function fn_nif_unico()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, "ProjetoFinal", pg_temp
as $$
begin
	if(TG_TABLE_NAME <> 'paciente' and exists (select 1 from paciente where nif = new.nif)) 
	or
	  (TG_TABLE_NAME <> 'medico' and exists (select 1 from medico where nif = new.nif))
	or
	  (TG_TABLE_NAME <> 'rececionista' and exists (select 1 from rececionista where nif = new.nif))
	or
	  (TG_TABLE_NAME <> 'administrador' and exists (select 1 from administrador where nif = new.nif))
	then
	  raise exception 'RN10: o NIF % já está registado noutra pessoa', new.nif
	  using errcode = 'check_violation';
	end if;

	return new;
end;
$$;

drop trigger if exists  trg_nif_unico on paciente;
create trigger trg_nif_unico
	before insert or update of nif on paciente
	for each row execute function fn_nif_unico();

drop trigger if exists  trg_nif_unico on medico;
create trigger trg_nif_unico
	before insert or update of nif on medico
	for each row execute function fn_nif_unico();

drop trigger if exists  trg_nif_unico on rececionista;
create trigger trg_nif_unico
	before insert or update of nif on rececionista 
	for each row execute function fn_nif_unico();

drop trigger if exists  trg_nif_unico on administrador;
create trigger trg_nif_unico
	before insert or update of nif on administrador  
	for each row execute function fn_nif_unico();

