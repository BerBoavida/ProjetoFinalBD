-- =====================================================================
-- DentalCare - Dados de teste (inserts múltiplos)
-- Executar depois de criar as tabelas.
-- =====================================================================

-- Administradores
-- (password: valores de exemplo; numa aplicação real guarda-se um hash)
INSERT INTO administrador (id_administrador, nome, nif, telefone, email, username, password, ativo) VALUES
(1, 'Helena Matos',  '201234567', '912000001', 'helena.matos@dentalcare.pt',  'hmatos',  '$2b$10$hashExemploAdmin1', TRUE),
(2, 'Ricardo Faria', '202345678', '912000002', 'ricardo.faria@dentalcare.pt', 'rfaria',  '$2b$10$hashExemploAdmin2', TRUE);

-- Rececionistas
INSERT INTO rececionista (id_rececionista, nome, nif, telefone, email, username, password, ativo) VALUES
(1, 'Sofia Lopes',   '213456789', '913000001', 'sofia.lopes@dentalcare.pt',   'slopes',   '$2b$10$hashExemploRec1', TRUE),
(2, 'Marta Gaspar',  '214567890', '913000002', 'marta.gaspar@dentalcare.pt',  'mgaspar',  '$2b$10$hashExemploRec2', TRUE),
(3, 'João Teixeira', '215678901', '913000003', 'joao.teixeira@dentalcare.pt', 'jteixeira','$2b$10$hashExemploRec3', TRUE);

-- Médicos dentistas
INSERT INTO medico (id_medico, nome, nif, telefone, email, username, password, ativo) VALUES
(1, 'Miguel Andrade',   '223456781', '914000001', 'miguel.andrade@dentalcare.pt',   'mandrade',  '$2b$10$hashExemploMed1', TRUE),
(2, 'Inês Carvalho',    '223456782', '914000002', 'ines.carvalho@dentalcare.pt',    'icarvalho', '$2b$10$hashExemploMed2', TRUE),
(3, 'Tiago Monteiro',   '223456783', '914000003', 'tiago.monteiro@dentalcare.pt',   'tmonteiro', '$2b$10$hashExemploMed3', TRUE),
(4, 'Beatriz Fontes',   '223456784', '914000004', 'beatriz.fontes@dentalcare.pt',   'bfontes',   '$2b$10$hashExemploMed4', TRUE);

-- Pacientes
INSERT INTO paciente (id_paciente, nome, nif, telefone, email, morada, ativo) VALUES
(1,  'Ana Ribeiro',      '234567891', '915000001', 'ana.ribeiro@email.pt',      'Rua das Flores 12, Santarém',          TRUE),
(2,  'Carlos Pinto',     '234567892', '915000002', 'carlos.pinto@email.pt',     'Av. Bernardo Santareno 45, Santarém',  TRUE),
(3,  'Daniela Sousa',    '234567893', '915000003', NULL,                        'Rua Capelo e Ivens 8, Santarém',       TRUE),
(4,  'Eduardo Martins',  '234567894', '915000004', 'eduardo.martins@email.pt',  'Largo do Seminário 3, Santarém',       TRUE),
(5,  'Filipa Antunes',   '234567895', '915000005', 'filipa.antunes@email.pt',   'Rua Serpa Pinto 21, Santarém',         TRUE),
(6,  'Gonçalo Nunes',    '234567896', '915000006', NULL,                        'Travessa do Carmo 5, Cartaxo',         TRUE),
(7,  'Helena Cardoso',   '234567897', '915000007', 'helena.cardoso@email.pt',   'Rua do Cais 30, Almeirim',             TRUE),
(8,  'Igor Batista',     '234567898', '915000008', 'igor.batista@email.pt',     'Rua 25 de Abril 17, Santarém',         TRUE),
(9,  'Joana Freitas',    '234567899', '915000009', 'joana.freitas@email.pt',    'Praceta dos Pinheiros 9, Tomar',       TRUE),
(10, 'Luís Moreira',     '234567800', '915000010', 'luis.moreira@email.pt',     'Rua da Esperança 40, Santarém',        FALSE);

-- Catálogo de tratamentos
INSERT INTO tratamento (id_tratamento, designacao, descricao, preco_referencia) VALUES
(1,  'Consulta de avaliação',  'Observação clínica e plano de tratamento',        25.00),
(2,  'Destartarização',        'Remoção de tártaro e polimento',                  50.00),
(3,  'Restauração simples',    'Restauração a resina de uma face',                60.00),
(4,  'Restauração complexa',   'Restauração a resina de várias faces',            90.00),
(5,  'Extração simples',       'Extração de dente sem complicações',              55.00),
(6,  'Extração de dente do siso', 'Extração cirúrgica de dente incluso',         120.00),
(7,  'Desvitalização',         'Tratamento endodôntico de canal',                150.00),
(8,  'Branqueamento',          'Branqueamento dentário em consultório',          180.00),
(9,  'Coroa cerâmica',         'Coroa total em cerâmica',                        450.00),
(10, 'Implante dentário',      'Colocação de implante em titânio',               900.00),
(11, 'Selante de fissuras',    'Aplicação preventiva de selante',                 30.00),
(12, 'Radiografia periapical', 'Radiografia de um dente ou zona',                 10.00);

-- Materiais clínicos (stock_atual = stock existente neste momento)
INSERT INTO material (id_material, designacao, stock_atual, stock_minimo) VALUES
(1,  'Anestésico local (carpule)',        109, 30),
(2,  'Resina composta (seringa)',          21, 10),
(3,  'Cimento de ionómero de vidro',       14,  5),
(4,  'Luvas de nitrilo (caixa)',           38, 10),
(5,  'Máscaras cirúrgicas (caixa)',        30, 10),
(6,  'Fio de sutura (embalagem)',           4,  5),
(7,  'Pasta de polimento (frasco)',         5,  5),
(8,  'Agulhas dentárias (unidade)',       195, 50),
(9,  'Gel branqueador (seringa)',           3,  5),
(10, 'Película radiográfica (unidade)',    55, 20);

-- Consultas
INSERT INTO consulta (id_consulta, id_paciente, id_medico, data_hora_inicio, data_hora_fim, estado, diagnostico, observacoes) VALUES
-- Realizadas
(1,  1, 1, '2026-11-03 09:00', '2026-11-03 09:30', 'Realizada', 'Cáries nos dentes 16 e 26',          'Avaliação inicial'),
(2,  2, 1, '2026-11-03 10:00', '2026-11-03 10:45', 'Realizada', 'Tártaro generalizado',                NULL),
(3,  3, 2, '2026-11-04 14:00', '2026-11-04 15:00', 'Realizada', 'Cárie profunda no dente 36',          NULL),
(4,  4, 2, '2026-11-10 15:00', '2026-11-10 16:30', 'Realizada', 'Dente 48 incluso',                    'Sutura e repouso recomendados'),
(5,  5, 3, '2026-11-12 09:30', '2026-11-12 10:30', 'Realizada', 'Necrose pulpar no dente 21',          NULL),
(6,  1, 1, '2026-11-17 09:00', '2026-11-17 10:00', 'Realizada', 'Restauração dos dentes 16 e 26',      NULL),
(7,  6, 3, '2026-11-19 11:00', '2026-11-19 12:00', 'Realizada', 'Pigmentação dentária',                NULL),
(8,  7, 4, '2026-11-24 10:00', '2026-11-24 10:30', 'Realizada', 'Sem alterações',                      'Revisão anual'),
(9,  8, 4, '2026-12-01 16:00', '2026-12-01 17:30', 'Realizada', 'Fratura coronária do dente 11',       NULL),
(10, 9, 2, '2026-12-02 09:00', '2026-12-02 09:45', 'Realizada', 'Gengivite ligeira',                   NULL),
(11, 10, 1, '2026-12-09 14:00', '2026-12-09 15:00', 'Realizada', 'Cárie no dente 24',                  NULL),
(12, 3, 2, '2026-12-10 14:00', '2026-12-10 14:45', 'Realizada', 'Controlo pós-tratamento',             NULL),
(14, 5, 3, '2026-12-16 09:30', '2026-12-16 10:00', 'Realizada', 'Controlo da desvitalização',          NULL),
(15, 4, 2, '2026-12-18 11:00', '2026-12-18 11:30', 'Realizada', 'Controlo pós-extração',               NULL),
-- Cancelada
(13, 2, 3, '2026-12-15 10:00', '2026-12-15 10:30', 'Cancelada', NULL,                                  'Cancelada pelo paciente'),
-- Marcadas
(16, 6, 3, '2026-12-23 10:00', '2026-12-23 10:30', 'Marcada',   NULL, NULL),
(17, 7, 4, '2026-12-28 11:00', '2026-12-28 12:00', 'Marcada',   NULL, NULL),
(18, 9, 2, '2027-01-05 15:00', '2027-01-05 15:45', 'Marcada',   NULL, NULL),
(19, 10, 1, '2027-01-07 09:00', '2027-01-07 09:30', 'Marcada',  NULL, NULL),
(20, 8, 4, '2027-01-12 10:00', '2027-01-12 10:45', 'Marcada',   NULL, NULL);

-- Tratamentos realizados (preco_aplicado = preço no momento do registo)
INSERT INTO tratamento_realizado (id_tratamento_realizado, id_consulta, id_tratamento, quantidade, preco_aplicado) VALUES
(1,  1,  1,  1,  25.00),
(2,  1,  12, 1,  10.00),
(3,  2,  2,  1,  45.00),   -- preço anterior da destartarização
(4,  3,  4,  1,  90.00),
(5,  4,  6,  1, 120.00),
(6,  5,  7,  1, 150.00),
(7,  5,  12, 1,  10.00),
(8,  6,  3,  2,  60.00),   -- dois dentes
(9,  7,  8,  1, 180.00),
(10, 8,  1,  1,  25.00),
(11, 8,  12, 1,  10.00),
(12, 9,  9,  1, 450.00),
(13, 10, 2,  1,  50.00),
(14, 11, 3,  1,  60.00),
(15, 12, 1,  1,  25.00),
(16, 14, 1,  1,  25.00),
(17, 14, 12, 1,  10.00),
(18, 15, 1,  1,  25.00);

-- Consumo de materiais por tratamento realizado
INSERT INTO consumo_material (id_tratamento_realizado, id_material, quantidade) VALUES
(2,  10, 1),
(3,  7,  1),
(4,  1,  2), (4,  2,  1), (4,  8,  1),
(5,  1,  3), (5,  6,  1), (5,  8,  1), (5,  4,  1),
(6,  1,  2), (6,  8,  1),
(7,  10, 1),
(8,  1,  2), (8,  2,  2), (8,  8,  1),
(9,  9,  1), (9,  7,  1),
(11, 10, 1),
(12, 1,  1), (12, 3,  1), (12, 8,  1), (12, 4,  1),
(13, 7,  1),
(14, 1,  1), (14, 2,  1), (14, 8,  1),
(17, 10, 1);

-- Pagamentos (alguns parciais; a consulta 15 ainda não foi paga)
INSERT INTO pagamento (id_pagamento, id_consulta, id_rececionista, valor, data_pagamento) VALUES
(1,  1,  1,  35.00, '2026-11-03'),
(2,  2,  1,  45.00, '2026-11-03'),
(3,  3,  2,  50.00, '2026-11-04'),
(4,  3,  2,  40.00, '2026-11-18'),
(5,  4,  2, 120.00, '2026-11-10'),
(6,  5,  3, 160.00, '2026-11-12'),
(7,  6,  1,  60.00, '2026-11-17'),
(8,  6,  1,  60.00, '2026-12-01'),
(9,  7,  3, 180.00, '2026-11-19'),
(10, 8,  2,  35.00, '2026-11-24'),
(11, 9,  3, 200.00, '2026-12-01'),
(12, 9,  3, 250.00, '2026-12-15'),
(13, 10, 1,  50.00, '2026-12-02'),
(14, 11, 2,  60.00, '2026-12-09'),
(15, 12, 1,  25.00, '2026-12-10'),
(16, 14, 3,  35.00, '2026-12-16');