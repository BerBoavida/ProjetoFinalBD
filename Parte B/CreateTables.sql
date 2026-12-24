drop table if exists pagamento cascade;
drop table if exists consumo_material  cascade;
drop table if exists tratamento_realizado  cascade;
drop table if exists material cascade;
drop table if exists tratamento  cascade;
drop table if exists consulta cascade;
drop table if exists rececionista  cascade;
drop table if exists medico cascade;
drop table if exists paciente cascade;
drop table if exists administrador  cascade;



create table administrador (
	id_administrador int primary key,
	nome varchar(100) not null,
	nif varchar(9) unique not null,
	telefone varchar(13) not null,
	email varchar(100),
	username varchar(50) unique not null,
	password varchar(255) not null,
	ativo boolean not null default true,
	check (length(nif)=9)
);

create table paciente(
	id_paciente int primary key,
	nome varchar(100) not null,
	nif varchar(9) unique not null,
	telefone varchar(13) not null,
	email varchar(100),
	morada varchar(200),
	ativo boolean not null default true,
	check (length(nif)=9)
);

create table medico(
	id_medico int primary key,
	nome varchar(100) not null,
	nif varchar(9) unique not null,
	telefone varchar(13) not null,
	email varchar(100),
	username varchar(50) unique not null,
	password varchar(255) not null,
	ativo boolean not null default true,
	check (length(nif)=9)
);

create table rececionista(
	id_rececionista int primary key,
	nome varchar(100) not null,
	nif varchar(9) unique not null,
	telefone varchar(13) not null,
	email varchar(100),
	username varchar(50) unique not null,
	password varchar(255) not null,
	ativo boolean not null default true,
	check (length(nif)=9)
);

create table consulta(
	id_consulta int primary key,
	id_paciente int not null,
	id_medico int not null,
	data_hora_inicio timestamp not null,
	data_hora_fim timestamp not null,
	estado varchar(20) not null default 'Marcada',
	diagnostico text,
	observacoes text,
	
	check (estado in ('Marcada','Realizada','Cancelada')),
	
	check (data_hora_fim > data_hora_inicio),
	
	constraint fk_paciente foreign key (id_paciente) 
		references paciente(id_paciente) on delete restrict,
	
	constraint fk_medico foreign key (id_medico)
		references medico(id_medico) on delete restrict	
);

create table tratamento(
	id_tratamento int primary key,
	designacao varchar(100) not null unique,
	descricao text,
	preco_referencia decimal(10,2) not null,
	
	check (preco_referencia >=0)
);

create table tratamento_realizado(
	id_tratamento_realizado int primary key,
	id_consulta int not null,
	id_tratamento int not null,
	quantidade int not null,
	preco_aplicado decimal(10,2) not null,
	
	check (quantidade > 0),
	
	check(preco_aplicado >=0),
	
	constraint fk_consulta foreign key (id_consulta)
		references consulta(id_consulta) on delete restrict,
		
	constraint fk_tratamento foreign key (id_tratamento)
		references tratamento(id_tratamento) on delete restrict
);

create table material (
	id_material int primary key,
	designacao varchar(100) unique not null,
	stock_atual int not null default 0,
	stock_minimo int not null default 0,
	
	check (stock_atual >= 0),
	check (stock_minimo >= 0)
);

create table consumo_material (
	id_tratamento_realizado int not null,
	id_material int not null,
	quantidade int not null,
	
	check (quantidade > 0),
	
	constraint pk_consumo_material primary key(id_tratamento_realizado,id_material),
	
	constraint fk_tratamento foreign key (id_tratamento_realizado)
	references tratamento_realizado(id_tratamento_realizado) on delete restrict,
	
	constraint fk_material foreign key (id_material)
	references material(id_material) on delete restrict
);

create table pagamento (
	id_pagamento int primary key,
	id_consulta int not null,
	id_rececionista int not null,
	valor decimal(10,2) not null,
	data_pagamento date not null default current_date,
	
	check (valor > 0),
	
	constraint fk_consulta foreign key (id_consulta)
	references consulta(id_consulta) on delete restrict,
	
	constraint fk_rececionista foreign key (id_rececionista)
	references rececionista(id_rececionista) on delete restrict
);