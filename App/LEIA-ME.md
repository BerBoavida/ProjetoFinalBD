# DentalCare — interface de teste (Flask + PostgreSQL na Neon)

## Correr
1. Instalar Python 3 e, nesta pasta: `pip install -r requirements.txt`
2. `python app.py`
3. Abrir http://127.0.0.1:5000 e colar a string de ligação da Neon
   (botão **Connect**, com *Connection pooling* desligado).

## Primeira vez
Entrar como `neondb_owner`, ver a página **Estado**. Se houver objetos em falta,
carregar em **Instalar / corrigir objetos** (não apaga nem altera dados).

O `Parte B/Triggers.sql` original usa `search_path ... "ProjetoFinal"`. Se as tabelas
estão no esquema `public`, os triggers falham com `relation "medico" does not exist`.
A aplicação substitui esse nome pelo esquema onde as tabelas estão. Convém corrigir
também o ficheiro do projeto.

## Roteiro de demonstração
| Página | O que mostra |
|---|---|
| Dados | tabelas e view |
| Operações | inserir e atualizar; a BD aceita ou recusa |
| Consultas (C) | as consultas de consultas.sql |
| Regras (B) | 19 testes de restrições, triggers, view e procedure (ROLLBACK) |
| Transações (D) | COMMIT/ROLLBACK e duas sessões em concorrência |
| Segurança (E/G) | permissões por perfil, RLS, SQL injection |
| Otimização (F) | EXPLAIN ANALYZE antes e depois dos índices (ROLLBACK) |

## Perfis
Sair e entrar com `admin_cloud`, `rececao_cloud` ou `mandrade`, usando a mesma string
e preenchendo utilizador e password. Se ainda não tiverem password, definir no
SQL Editor da Neon: `ALTER ROLE mandrade PASSWORD '...';` (password forte).

## Notas
- Transações, Regras e Otimização precisam do `neondb_owner`.
- As transações usam registos temporários com ids negativos, apagados no fim.
- A otimização gera muitos dados temporários; usar de preferência uma branch de teste da Neon.
- A aplicação é para uso local: não publicar na internet.
