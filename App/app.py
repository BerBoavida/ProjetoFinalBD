"""Interface mínima (Flask) para testar a BD DentalCare na Neon.

A aplicação NÃO valida regras de negócio: envia os pedidos ao PostgreSQL
(sempre com parâmetros) e mostra o que a base de dados responde.
"""
import re
import secrets
import threading
import time
from pathlib import Path

import psycopg2
from flask import Flask, redirect, render_template_string, request, session

app = Flask(__name__)
app.secret_key = secrets.token_hex(32)
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"
SQL = Path(__file__).parent / "sql"
LIGACOES = {}  # credenciais ficam só em memória, nunca no cookie nem em disco

INDICES = """
CREATE INDEX IF NOT EXISTS idx_consulta_medico_data ON consulta (id_medico, data_hora_inicio);
CREATE INDEX IF NOT EXISTS idx_consulta_paciente_data ON consulta (id_paciente, data_hora_inicio DESC);
CREATE INDEX IF NOT EXISTS idx_tratamento_realizado_consulta ON tratamento_realizado (id_consulta);
"""


# ---------------------------------------------------------------- ligação
def ligar():
    cfg = LIGACOES[session["sid"]]
    conn = psycopg2.connect(cfg["dsn"], **cfg["extra"])
    if cfg["esquema"] != "public":
        with conn.cursor() as cur:
            cur.execute('SET search_path = "%s", public' % cfg["esquema"].replace('"', '""'))
        conn.commit()
    return conn


def correr(cur, sql, params=None):
    """Executa e devolve (colunas, linhas) ou None se não houver resultado."""
    cur.execute(sql, params)
    if cur.description:
        return [d[0] for d in cur.description], cur.fetchall()
    return None


def erro_txt(e):
    return f"[{e.pgcode or '-'}] {str(e).strip()}"


def bloco(titulo, tabela=None, msg="", ok=None):
    return {"titulo": titulo, "tabela": tabela, "msg": msg, "ok": ok}


def executar(titulo, sql, params=None):
    """Uma operação = uma transação (COMMIT se correr bem, ROLLBACK se falhar)."""
    conn = ligar()
    try:
        with conn.cursor() as cur:
            t = correr(cur, sql, params)
            n = cur.rowcount
        conn.commit()
        msg = f"Aceite pela base de dados ({max(n, 0)} linha(s))."
        if n == 0 and sql.lstrip().startswith(("UPDATE", "DELETE")):
            msg = "0 linhas alteradas: o id não existe ou a política RLS não permite mexer nessa linha."
        return bloco(titulo, t, msg, True)
    except psycopg2.Error as e:
        conn.rollback()
        return bloco(titulo, msg="Recusado pela base de dados: " + erro_txt(e), ok=False)
    finally:
        conn.close()


def instrucoes(texto):
    """Separa um script simples (sem ';' dentro de strings) em instruções."""
    limpo = re.sub(r"--[^\n]*", "", texto)
    return [s.strip() for s in limpo.split(";") if s.strip()]


# ---------------------------------------------------------------- HTML
BASE = """<!doctype html><html lang="pt"><meta charset="utf-8"><title>DentalCare</title>
<style>body{font-family:sans-serif;margin:20px;max-width:1100px}nav a{margin-right:14px}
table{border-collapse:collapse;margin:8px 0;font-size:14px}td,th{border:1px solid #bbb;padding:3px 8px;text-align:left}
.ok{color:#087a20}.mau{color:#b00020}form{margin:6px 0}fieldset{margin:8px 0}pre{background:#f3f3f3;padding:8px;overflow:auto}</style>
<h2>DentalCare — PostgreSQL na Neon</h2>
{% if user %}<nav><a href="/">Estado</a><a href="/dados">Dados</a><a href="/operacoes">Operações</a>
<a href="/consultas">Consultas (C)</a><a href="/regras">Regras (B)</a><a href="/transacoes">Transações (D)</a>
<a href="/seguranca">Segurança (E)</a><a href="/otimizacao">Otimização (F)</a>
<a href="/sair">Sair ({{user}})</a></nav>{% endif %}
<h3>{{titulo}}</h3>{{corpo|safe}}
{% for b in blocos %}<h4 class="{{'ok' if b.ok else 'mau' if b.ok == False else ''}}">{{b.titulo}}</h4>
{% if b.msg %}<pre>{{b.msg}}</pre>{% endif %}
{% if b.tabela %}<table><tr>{% for c in b.tabela[0] %}<th>{{c}}</th>{% endfor %}</tr>
{% for l in b.tabela[1] %}<tr>{% for v in l %}<td>{{'' if v is none else v}}</td>{% endfor %}</tr>{% endfor %}</table>
<small>{{b.tabela[1]|length}} linha(s)</small>{% endif %}{% endfor %}</html>"""


def pagina(titulo, corpo="", blocos=()):
    user = LIGACOES.get(session.get("sid"), {}).get("user")
    return render_template_string(BASE, titulo=titulo, corpo=corpo, blocos=blocos, user=user)


def botao(nome, valor, texto):
    return f'<form method="post" style="display:inline"><button name="{nome}" value="{valor}">{texto}</button></form> '


@app.before_request
def exigir_ligacao():
    if request.path != "/ligar" and session.get("sid") not in LIGACOES:
        return redirect("/ligar")


@app.route("/ligar", methods=["GET", "POST"])
def pagina_ligar():
    blocos = []
    if request.method == "POST":
        dsn = request.form["dsn"].strip()
        extra = {k: request.form[k] for k in ("user", "password") if request.form[k]}
        try:
            conn = psycopg2.connect(dsn, **extra)
            with conn.cursor() as cur:
                _, l = correr(cur, "SELECT session_user")
                user = l[0][0]
                _, l = correr(cur, "SELECT schemaname FROM pg_tables WHERE tablename='tratamento_realizado' "
                                   "ORDER BY schemaname <> 'public'")
            conn.close()
            if not l:
                blocos = [bloco("Ligação feita, mas as tabelas do projeto não existem nesta base de dados.", ok=False)]
            else:
                session["sid"] = secrets.token_hex(16)
                LIGACOES[session["sid"]] = {"dsn": dsn, "extra": extra, "user": user, "esquema": l[0][0]}
                return redirect("/")
        except psycopg2.Error as e:
            blocos = [bloco("Falha na ligação", msg=erro_txt(e), ok=False)]
    corpo = """<form method="post">
    <p>String de ligação da Neon (botão <b>Connect</b>, com <i>Connection pooling</i> desligado):<br>
    <input name="dsn" size="110" type="password" required placeholder="postgresql://neondb_owner:...@ep-....neon.tech/neondb?sslmode=require"></p>
    <p>Para entrar com outro perfil (opcional):<br>
    utilizador <input name="user" placeholder="admin_cloud / rececao_cloud / mandrade">
    password <input name="password" type="password"></p><button>Ligar</button></form>"""
    return pagina("Ligar à base de dados", corpo, blocos)


@app.route("/sair")
def sair():
    LIGACOES.pop(session.pop("sid", None), None)
    return redirect("/ligar")


# ---------------------------------------------------------------- estado
@app.route("/", methods=["GET", "POST"])
def estado():
    esquema = LIGACOES[session["sid"]]["esquema"]
    blocos = []
    if request.method == "POST":
        alvo = '"' + esquema.replace('"', '""') + '"'
        triggers = (SQL / "Triggers.sql").read_text(encoding="utf-8-sig").replace('"ProjetoFinal"', alvo)
        correcoes = (SQL / "Correcoes.sql").read_text(encoding="utf-8-sig").replace(
            "pg_catalog, public,", f"pg_catalog, {alvo},")
        script = triggers + "\n" + correcoes + "\n" + (SQL / "objetos.sql").read_text(encoding="utf-8-sig") + "\n" + INDICES
        blocos.append(executar("Instalar triggers, funções, view, procedure e índices", script))
    blocos.append(executar("Ligação", "SELECT current_database() AS bd, session_user AS utilizador, version() AS versao"))
    blocos.append(executar("Objetos do projeto (esquema %s)" % esquema, """
        SELECT v.tipo, v.nome, CASE
          WHEN v.tipo='tabela' AND EXISTS(SELECT 1 FROM pg_tables WHERE schemaname=%(e)s AND tablename=v.nome) THEN 'OK'
          WHEN v.tipo='view' AND EXISTS(SELECT 1 FROM pg_views WHERE schemaname=%(e)s AND viewname=v.nome) THEN 'OK'
          WHEN v.tipo='índice' AND EXISTS(SELECT 1 FROM pg_indexes WHERE schemaname=%(e)s AND indexname=v.nome) THEN 'OK'
          WHEN v.tipo='função/procedure' AND EXISTS(SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
               WHERE n.nspname=%(e)s AND p.proname=v.nome) THEN 'OK'
          WHEN v.tipo='função de trigger' THEN COALESCE((SELECT CASE
               WHEN NOT EXISTS(SELECT 1 FROM pg_trigger t WHERE t.tgfoid=p.oid) THEN 'SEM TRIGGER'
               WHEN array_to_string(p.proconfig, ',') LIKE '%%' || %(e)s || '%%' THEN 'OK'
               ELSE 'search_path ERRADO' END
             FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
             WHERE n.nspname=%(e)s AND p.proname=v.nome), 'EM FALTA')
          ELSE 'EM FALTA' END AS estado
        FROM (VALUES ('tabela','administrador'),('tabela','paciente'),('tabela','medico'),('tabela','rececionista'),
          ('tabela','consulta'),('tabela','tratamento'),('tabela','tratamento_realizado'),('tabela','material'),
          ('tabela','consumo_material'),('tabela','pagamento'),
          ('função de trigger','fn_consulta_sem_sobreposicao'),('função de trigger','fn_consulta_estado'),
          ('função de trigger','fn_tratamento_consulta_realizada'),('função de trigger','fn_consumo_stock'),
          ('função de trigger','fn_pagamento_valido'),('função de trigger','fn_nif_unico'),
          ('função de trigger','fn_rn8_tratamento'),('função de trigger','fn_nif_bloqueio'),
          ('função de trigger','fn_sem_eliminar'),
          ('função/procedure','fn_total_consulta'),('função/procedure','fn_total_pago_consulta'),
          ('função/procedure','pr_registar_consumo'),('view','vw_consulta_resumo'),
          ('índice','idx_consulta_medico_data'),('índice','idx_consulta_paciente_data'),
          ('índice','idx_tratamento_realizado_consulta')) AS v(tipo,nome)""", {"e": esquema}))
    corpo = ("<p>Se algo não estiver OK, entra como <b>neondb_owner</b> e carrega no botão. "
             "Não apaga nem altera dados.</p>" + botao("instalar", "1", "Instalar / corrigir objetos"))
    return pagina("Estado da base de dados", corpo, blocos)


# ---------------------------------------------------------------- dados
TABELAS = {
    "paciente": "*", "medico": "id_medico, nome, nif, telefone, email, username, ativo",
    "rececionista": "id_rececionista, nome, nif, telefone, email, username, ativo",
    "administrador": "id_administrador, nome, nif, telefone, email, username, ativo",
    "consulta": "*", "tratamento": "*", "tratamento_realizado": "*", "material": "*",
    "consumo_material": "*", "pagamento": "*", "vw_consulta_resumo": "*",
}


@app.route("/dados")
def dados():
    t = request.args.get("t", "paciente")
    if t not in TABELAS:
        t = "paciente"
    cols = TABELAS[t]
    if t == "consulta":  # perfis sem acesso clínico não podem pedir diagnóstico
        conn = ligar()
        with conn.cursor() as cur:
            _, l = correr(cur, "SELECT has_column_privilege('consulta','diagnostico','SELECT'), "
                               "has_column_privilege('consulta','id_paciente','SELECT')")
        conn.close()
        clinico, ve_paciente = l[0]
        if not clinico:
            cols = "id_consulta, " + ("id_paciente, " if ve_paciente else "") + "id_medico, data_hora_inicio, data_hora_fim, estado"
    corpo = " | ".join(f'<a href="/dados?t={n}">{n}</a>' for n in TABELAS)
    return pagina("Dados", corpo, [executar(t, f"SELECT {cols} FROM {t} ORDER BY 1 DESC LIMIT 200")])


# ---------------------------------------------------------------- operações
def inserir(titulo, sql, params):
    """As PK não são SERIAL: usa o maior id + 1. Com RLS o médico não vê todos os
    registos, por isso se o id já existir tenta o seguinte."""
    tabela = re.match(r"INSERT INTO (\w+)", sql).group(1)
    r = executar(titulo, f"SELECT GREATEST(COALESCE(MAX(id_{tabela}), 0), 0) + 1 FROM {tabela} WHERE id_{tabela} < 1000000000")  # ignora ids antigos da app
    if not r["ok"]:
        return r
    novo = r["tabela"][1][0][0]
    for novo in range(novo, novo + 200):
        b = executar(titulo, sql, {**params, "novo_id": novo})
        if f"{tabela}_pkey" not in b["msg"]:
            break
    if b["ok"]:
        b["msg"] += f" Novo id: {novo}"
    return b

# chave: (título, [campos], SQL). "novo_id" é calculado em inserir().
OPERACOES = {
    "paciente": ("Novo paciente", ["nome", "nif", "telefone"],
                 "INSERT INTO paciente (id_paciente,nome,nif,telefone) VALUES (%(novo_id)s,%(nome)s,%(nif)s,%(telefone)s)"),
    "ativo": ("Ativar/desativar paciente", ["id_paciente", "ativo"],
              "UPDATE paciente SET ativo=%(ativo)s WHERE id_paciente=%(id_paciente)s"),
    "marcar": ("Marcar consulta (RN1)", ["id_paciente", "id_medico", "inicio", "fim"],
               "INSERT INTO consulta (id_consulta,id_paciente,id_medico,data_hora_inicio,data_hora_fim,estado) VALUES "
               "(%(novo_id)s,%(id_paciente)s,%(id_medico)s,%(inicio)s,%(fim)s,'Marcada')"),
    "estado": ("Mudar estado da consulta (RN4)", ["id_consulta", "estado"],
               "UPDATE consulta SET estado=%(estado)s WHERE id_consulta=%(id_consulta)s"),
    "diagnostico": ("Registar diagnóstico (só médico ou dono)", ["id_consulta", "diagnostico"],
                    "UPDATE consulta SET diagnostico=%(diagnostico)s WHERE id_consulta=%(id_consulta)s"),
    "tratamento": ("Registar tratamento realizado (RN4)", ["id_consulta", "id_tratamento", "quantidade", "preco"],
                   "INSERT INTO tratamento_realizado VALUES (%(novo_id)s,%(id_consulta)s,%(id_tratamento)s,"
                   "%(quantidade)s,%(preco)s)"),
    "consumo": ("Registar consumo de material — procedure (RN6)", ["id_tratamento_realizado", "id_material", "quantidade"],
                "CALL pr_registar_consumo(%(id_tratamento_realizado)s::int,%(id_material)s::int,%(quantidade)s::int)"),
    "pagamento": ("Registar pagamento (RN7, RN8)", ["id_consulta", "id_rececionista", "valor"],
                  "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES "
                  "(%(novo_id)s,%(id_consulta)s,%(id_rececionista)s,%(valor)s)"),
}


AJUDA = {"ativo": "ativo: true ou false", "inicio": "inicio: AAAA-MM-DD HH:MM", "fim": "fim: AAAA-MM-DD HH:MM",
         "estado": "Marcada/Realizada/Cancelada"}


@app.route("/operacoes", methods=["GET", "POST"])
def operacoes():
    blocos = []
    if request.method == "POST":
        titulo, campos, sql = OPERACOES[request.form["op"]]
        params = {c: request.form.get(c) or None for c in campos}
        if "%(novo_id)s" in sql:
            blocos.append(inserir(titulo, sql, params))
        else:
            blocos.append(executar(titulo, sql, params))
    corpo = ""
    for k, (titulo, campos, _) in OPERACOES.items():
        inputs = " ".join(f'<input name="{c}" placeholder="{AJUDA.get(c, c)}" size="24">' for c in campos)
        corpo += (f'<fieldset><legend>{titulo}</legend><form method="post">{inputs} '
                  f'<button name="op" value="{k}">Executar</button></form></fieldset>')
    return pagina("Operações (ficam gravadas)", corpo, blocos)


# ---------------------------------------------------------------- consultas C
def consultas_c():
    texto = (SQL / "consultas.sql").read_text(encoding="utf-8-sig")
    lista = []
    for parte in texto.split(";"):
        if re.sub(r"--[^\n]*", "", parte).strip():
            coment = [l.lstrip("- ").strip() for l in parte.splitlines() if l.strip().startswith("--")]
            coment = [c for c in coment if c and not c.startswith(("=", "DentalCare"))]
            lista.append((" — ".join(coment[:2]), parte.strip()))
    return lista


@app.route("/consultas", methods=["GET", "POST"])
def consultas():
    lista, blocos = consultas_c(), []
    if request.method == "POST":
        titulo, sql = lista[int(request.form["n"])]
        blocos = [executar(titulo, sql), bloco("SQL", msg=sql)]
    corpo = "".join(f"<div>{botao('n', i, 'Correr')} {t}</div>" for i, (t, _) in enumerate(lista))
    return pagina("Consultas SQL (componente C)", corpo, blocos)


# ---------------------------------------------------------------- dados de teste
PREPARAR = """
INSERT INTO paciente (id_paciente,nome,nif,telefone) VALUES (-1,'Teste Paciente','990000001','900000000'),(-2,'Teste Paciente 2','990000002','900000000');
INSERT INTO medico (id_medico,nome,nif,telefone,username,password) VALUES (-1,'Teste Medico','990000003','900000000','teste_med','x');
INSERT INTO rececionista (id_rececionista,nome,nif,telefone,username,password) VALUES (-1,'Teste Rececao','990000004','900000000','teste_rec','x');
INSERT INTO tratamento (id_tratamento,designacao,preco_referencia) VALUES (-1,'Teste tratamento',60);
INSERT INTO material (id_material,designacao,stock_atual,stock_minimo) VALUES (-1,'Teste material',3,0);
INSERT INTO consulta (id_consulta,id_paciente,id_medico,data_hora_inicio,data_hora_fim,estado) VALUES (-1,-1,-1,'2030-01-01 10:00','2030-01-01 10:30','Marcada');
"""
LIMPAR = [f"DELETE FROM {t} WHERE {c} < 0" for t, c in (
    ("pagamento", "id_consulta"), ("consumo_material", "id_material"), ("tratamento_realizado", "id_consulta"),
    ("consulta", "id_medico"), ("material", "id_material"), ("tratamento", "id_tratamento"),
    ("rececionista", "id_rececionista"), ("medico", "id_medico"), ("paciente", "id_paciente"))]

PESSOAS = ("paciente", "medico", "rececionista")
LIMPAR = ([f"ALTER TABLE {t} DISABLE TRIGGER USER" for t in PESSOAS] + LIMPAR
          + [f"ALTER TABLE {t} ENABLE TRIGGER USER" for t in PESSOAS])

REALIZADA = "UPDATE consulta SET estado='Realizada' WHERE id_consulta=-1; "
TRAT = REALIZADA + "INSERT INTO tratamento_realizado VALUES (-1,-1,-1,1,60); "
PAGA = TRAT + "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES (-1,-1,-1,60); "
CONS = ("INSERT INTO consulta (id_consulta,id_paciente,id_medico,data_hora_inicio,data_hora_fim,estado) "
        "VALUES (-2,{p},-1,'2030-01-01 {i}','2030-01-01 {f}','{e}')")

# (nome, SQL, texto esperado no erro | None = tem de ser aceite, SELECT de verificação, valor esperado)
REGRAS = [
    ("CHECK: NIF com 9 dígitos", "UPDATE paciente SET nif='123' WHERE id_paciente=-1", "check", None, None),
    ("UNIQUE: NIF repetido entre pacientes", "UPDATE paciente SET nif='990000001' WHERE id_paciente=-2", "unique", None, None),
    ("RN10: NIF repetido entre paciente e médico", "UPDATE paciente SET nif='990000003' WHERE id_paciente=-1", "RN10", None, None),
    ("CHECK: fim depois do início", CONS.format(p=-1, i="12:00", f="11:00", e="Marcada"), "check", None, None),
    ("CHECK: estado inválido", CONS.format(p=-1, i="12:00", f="13:00", e="Outro"), "check", None, None),
    ("FK: paciente inexistente", CONS.format(p=-99, i="12:00", f="13:00", e="Marcada"), "foreign key", None, None),
    ("FK RESTRICT: apagar tratamento já usado", TRAT + "DELETE FROM tratamento WHERE id_tratamento=-1", "foreign key", None, None),
    ("RN1: consultas sobrepostas", CONS.format(p=-2, i="10:15", f="10:45", e="Marcada"), "RN1", None, None),
    ("RN1: consulta logo a seguir é aceite", CONS.format(p=-2, i="10:30", f="11:00", e="Marcada"), None,
     "SELECT count(*) FROM consulta WHERE id_medico=-1", 2),
    ("RN4: tratamento em consulta não realizada", "INSERT INTO tratamento_realizado VALUES (-1,-1,-1,1,60)", "RN4", None, None),
    ("RN4: voltar a Marcada com tratamentos", TRAT + "UPDATE consulta SET estado='Marcada' WHERE id_consulta=-1", "RN4", None, None),
    ("RN6: consumo desconta stock (3-2=1)", TRAT + "CALL pr_registar_consumo(-1,-1,2)", None,
     "SELECT stock_atual FROM material WHERE id_material=-1", 1),
    ("RN6: apagar o consumo repõe o stock", TRAT + "CALL pr_registar_consumo(-1,-1,2); DELETE FROM consumo_material WHERE id_material=-1",
     None, "SELECT stock_atual FROM material WHERE id_material=-1", 3),
    ("RN6: stock insuficiente", TRAT + "CALL pr_registar_consumo(-1,-1,5)", "RN6", None, None),
    ("Procedure: quantidade inválida", TRAT + "CALL pr_registar_consumo(-1,-1,0)", "Quantidade", None, None),
    ("RN8: pagamento superior ao total", TRAT + "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES (-1,-1,-1,61)",
     "RN8", None, None),
    ("RN4: cancelar consulta com tratamentos e pagamentos", PAGA + "UPDATE consulta SET estado='Cancelada' WHERE id_consulta=-1",
     "RN4", None, None),
    ("Extra: pagar consulta cancelada", "UPDATE consulta SET estado='Cancelada' WHERE id_consulta=-1; "
     "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES (-1,-1,-1,10)", "RN9", None, None),
    ("View e funções: saldo após pagamento total", PAGA, None,
     "SELECT saldo FROM vw_consulta_resumo WHERE id_consulta=-1", 0),
    ("RN5: stock negativo", "UPDATE material SET stock_atual=-1 WHERE id_material=-1", "check", None, None),
    ("RN7: pagamento de valor zero", TRAT + "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES (-1,-1,-1,0)",
     "check", None, None),
    ("RN8: baixar o preço depois de pago", PAGA + "UPDATE tratamento_realizado SET preco_aplicado=1 WHERE id_consulta=-1",
     "RN8", None, None),
    ("RN8: apagar tratamento já pago", PAGA + "DELETE FROM tratamento_realizado WHERE id_consulta=-1", "RN8", None, None),
    ("RN11: eliminar paciente sem histórico", "DELETE FROM paciente WHERE id_paciente=-2", "RN11", None, None),
    ("RN11: eliminar médico", "DELETE FROM medico WHERE id_medico=-1", "RN11", None, None),
    ("RN11: desativar é aceite", "UPDATE paciente SET ativo=false WHERE id_paciente=-2", None,
     "SELECT count(*) FROM paciente WHERE id_paciente=-2 AND NOT ativo", 1),
]


def testar(conn, nome, sql, erro, verif, esperado):
    try:
        with conn.cursor() as cur:
            cur.execute(PREPARAR)
            try:
                cur.execute(sql)
            except psycopg2.Error as e:
                passou = erro is not None and erro.lower() in str(e).lower()
                return bloco(("PASSOU — " if passou else "FALHOU — ") + nome, msg=erro_txt(e), ok=passou)
            if erro:
                return bloco("FALHOU — " + nome, msg="Devia ter sido recusado, mas foi aceite.", ok=False)
            _, l = correr(cur, verif)
            passou = l[0][0] == esperado
            return bloco(("PASSOU — " if passou else "FALHOU — ") + nome, msg=f"Obtido {l[0][0]}, esperado {esperado}", ok=passou)
    except psycopg2.Error as e:
        return bloco("FALHOU (ao preparar/verificar) — " + nome, msg=erro_txt(e), ok=False)
    finally:
        conn.rollback()  # nada fica gravado


@app.route("/regras", methods=["GET", "POST"])
def regras():
    blocos = []
    if request.method == "POST":
        conn = ligar()
        blocos = [testar(conn, *r) for r in REGRAS]
        conn.close()
        total = sum(b["ok"] for b in blocos)
        blocos.insert(0, bloco(f"{total} de {len(blocos)} testes passaram", ok=total == len(blocos)))
    corpo = ("<p>Entrar como <b>neondb_owner</b>. Cada teste corre numa transação que termina em ROLLBACK.</p>"
             + botao("correr", "1", "Correr todos os testes"))
    return pagina("Regras de integridade (restrições e triggers)", corpo, blocos)


# ---------------------------------------------------------------- transações D
def com_dados_teste(funcao):
    """Grava dados de teste (ids negativos), corre o cenário e apaga-os no fim."""
    conn = ligar()
    try:
        with conn.cursor() as cur:
            for s in LIMPAR:
                cur.execute(s)
            cur.execute(PREPARAR)
        conn.commit()
        try:
            return funcao(conn)
        finally:
            conn.rollback()
            with conn.cursor() as cur:
                for s in LIMPAR:
                    cur.execute(s)
            conn.commit()
    except psycopg2.Error as e:
        conn.rollback()
        return [bloco("Não foi possível correr o cenário", msg=erro_txt(e), ok=False)]
    finally:
        conn.close()


def transacao(conn):
    blocos = []
    verif = ("SELECT c.estado, (SELECT stock_atual FROM material WHERE id_material=-1) AS stock, "
             "(SELECT count(*) FROM tratamento_realizado WHERE id_consulta=-1) AS tratamentos, "
             "(SELECT count(*) FROM pagamento WHERE id_consulta=-1) AS pagamentos FROM consulta c WHERE id_consulta=-1")
    pag = "INSERT INTO pagamento (id_pagamento,id_consulta,id_rececionista,valor) VALUES (-1,-1,-1,{})"
    casos = [
        ("Caso 2 — stock insuficiente: ROLLBACK de tudo", TRAT + "CALL pr_registar_consumo(-1,-1,5)"),
        ("Caso 3 — pagamento excessivo: ROLLBACK de tudo", TRAT + pag.format(100)),
        ("Caso 1 — transação completa: COMMIT", TRAT + "CALL pr_registar_consumo(-1,-1,1); " + pag.format(60)),
    ]
    for nome, sql in casos:
        try:
            with conn.cursor() as cur:
                cur.execute(sql)
            conn.commit()
            msg = "COMMIT"
        except psycopg2.Error as e:
            conn.rollback()
            msg = "ROLLBACK: " + erro_txt(e)
        with conn.cursor() as cur:
            tabela = correr(cur, verif)
        conn.commit()
        blocos.append(bloco(nome, tabela, msg))
    return blocos


def concorrencia(sql_a, sql_b, preparacao=""):
    def cenario(conn):
        if preparacao:
            with conn.cursor() as cur:
                cur.execute(preparacao)
            conn.commit()
        a, b, res = ligar(), ligar(), {}
        try:
            with a.cursor() as cur:
                cur.execute(sql_a)  # A fica com o bloqueio (ainda sem COMMIT)

            def sessao_b():
                t0 = time.time()
                try:
                    with b.cursor() as cur:
                        cur.execute("SET LOCAL lock_timeout = '20s'")
                        cur.execute(sql_b)
                    res["msg"] = "B foi aceite (não devia)."
                    res["ok"] = False
                except psycopg2.Error as e:
                    res["msg"], res["ok"] = erro_txt(e), e.pgcode == "23514"
                res["t"] = time.time() - t0
                b.rollback()

            th = threading.Thread(target=sessao_b)
            th.start()
            time.sleep(3)
            esperou = th.is_alive()
            a.commit()
            th.join()
            return [bloco("Sessão A: executou, esperou 3 s e fez COMMIT", ok=True),
                    bloco(f"Sessão B: {'ficou bloqueada' if esperou else 'NÃO bloqueou'} ({res['t']:.1f} s)",
                          msg=res["msg"], ok=res["ok"] and esperou)]
        finally:
            a.close()
            b.close()
    return cenario


@app.route("/transacoes", methods=["GET", "POST"])
def transacoes():
    blocos = []
    if request.method == "POST":
        c = request.form["c"]
        if c == "tx":
            blocos = com_dados_teste(transacao)
        elif c == "stock":  # stock 3: A e B querem 2 unidades cada
            prep = (TRAT + "INSERT INTO consulta VALUES (-3,-2,-1,'2030-02-01 10:00','2030-02-01 10:30','Realizada'); "
                    "INSERT INTO tratamento_realizado VALUES (-3,-3,-1,1,60)")
            blocos = com_dados_teste(concorrencia("CALL pr_registar_consumo(-1,-1,2)",
                                                  "CALL pr_registar_consumo(-3,-1,2)", prep))
        elif c == "nif":
            blocos = com_dados_teste(concorrencia(
                "INSERT INTO paciente (id_paciente,nome,nif,telefone) VALUES (-8,'A','990000088','9')",
                "INSERT INTO medico (id_medico,nome,nif,telefone,username,password) VALUES (-8,'B','990000088','9','teste_b','x')"))
        else:
            blocos = com_dados_teste(concorrencia(CONS.format(p=-1, i="15:00", f="15:30", e="Marcada"),
                                                  CONS.replace("(-2,", "(-3,").format(p=-2, i="15:15", f="15:45", e="Marcada")))
    corpo = ("<p>Entrar como <b>neondb_owner</b>. Usa dados de teste com ids negativos, apagados no fim.</p>"
             + botao("c", "tx", "Processo transacional (3 casos)")
             + botao("c", "stock", "Concorrência: mesmo stock")
             + botao("c", "agenda", "Concorrência: mesma agenda")
             + botao("c", "nif", "Concorrência: mesmo NIF (RN10)"))
    return pagina("Transações e concorrência (componente D)", corpo, blocos)


# ---------------------------------------------------------------- segurança E
@app.route("/seguranca", methods=["GET", "POST"])
def seguranca():
    blocos = []
    if request.method == "POST" and request.form["a"] == "perfil":
        testes = [
            ("Ler tratamentos", "SELECT count(*) FROM tratamento"),
            ("Ler pacientes (nº visível)", "SELECT count(*) FROM paciente"),
            ("Ler consultas (nº visível)", "SELECT count(id_consulta) FROM consulta"),
            ("Ler diagnósticos", "SELECT count(diagnostico) FROM consulta"),
            ("Ler pagamentos", "SELECT count(*) FROM pagamento"),
            ("Ler passwords dos médicos", "SELECT count(password) FROM medico"),
            ("Alterar observações da consulta 13 (ROLLBACK)", "UPDATE consulta SET observacoes='teste' WHERE id_consulta=13"),
        ]
        conn = ligar()
        linhas = []
        for nome, sql in testes:
            try:
                with conn.cursor() as cur:
                    t = correr(cur, sql)
                    res = f"{t[1][0][0]}" if t else f"{cur.rowcount} linha(s) afetada(s)"
                linhas.append((nome, "PERMITIDO", res))
            except psycopg2.Error as e:
                linhas.append((nome, "RECUSADO", erro_txt(e)))
            finally:
                conn.rollback()
        conn.close()
        blocos = [bloco("Permissões do utilizador atual", (["operação", "resultado", "detalhe"], linhas))]
    elif request.method == "POST" and request.form["a"] == "politicas":
        blocos = [executar("Políticas RLS", "SELECT tablename, policyname, roles::text, cmd FROM pg_policies ORDER BY 1,2"),
                  executar("Perfis e contas", "SELECT r.rolname AS conta, g.rolname AS perfil FROM pg_auth_members m "
                           "JOIN pg_roles r ON r.oid=m.member JOIN pg_roles g ON g.oid=m.roleid WHERE g.rolname LIKE 'clinica%%'", {})]
    elif request.method == "POST":
        entrada = "' OR '1'='1"
        conn = ligar()
        with conn.cursor() as cur:
            cur.execute("CREATE TEMP TABLE demo (nome text); INSERT INTO demo VALUES ('Ana'),('Bruno')")
            inseguro = correr(cur, "SELECT * FROM demo WHERE nome = '" + entrada + "'")  # só demonstração
            seguro = correr(cur, "SELECT * FROM demo WHERE nome = %s", (entrada,))
        conn.rollback()
        conn.close()
        blocos = [bloco(f"Inseguro (concatenação) com a entrada {entrada}", inseguro, ok=False),
                  bloco("Seguro (parâmetro) com a mesma entrada", seguro, ok=True)]
    corpo = ("<p>Para comparar perfis, sai e volta a entrar com cada conta.</p>"
             + botao("a", "perfil", "Testar o meu perfil") + botao("a", "politicas", "Ver políticas RLS e contas")
             + botao("a", "injecao", "SQL injection"))
    return pagina("Segurança (componente E)", corpo, blocos)


# ---------------------------------------------------------------- otimização F
def otimizacao_blocos():
    texto = (SQL / "F_Otimizacao.sql").read_text(encoding="utf-8-sig")
    dados_sinteticos = instrucoes(texto[texto.index("BEGIN;") + 6:texto.index("-- 2.")])
    explains = [s for s in instrucoes(texto[texto.index("-- 3."):texto.index("-- 4.")]) if s.startswith("EXPLAIN")]
    tabelas = ("medico", "paciente", "consulta", "tratamento_realizado")
    conn = ligar()
    blocos = []
    try:
        with conn.cursor() as cur:
            for t in tabelas:  # acelera a carga; é anulado pelo ROLLBACK
                cur.execute(f"ALTER TABLE {t} DISABLE TRIGGER USER")
            for s in dados_sinteticos:
                cur.execute(s.replace("public.", ""))
            cur.execute("DROP INDEX IF EXISTS idx_consulta_medico_data, idx_consulta_paciente_data, "
                        "idx_tratamento_realizado_consulta")
            for fase in ("ANTES", "DEPOIS"):
                if fase == "DEPOIS":
                    cur.execute(INDICES)
                cur.execute("ANALYZE consulta; ANALYZE tratamento_realizado")
                for i, s in enumerate(explains, 1):
                    _, l = correr(cur, s.replace("public.", ""))
                    blocos.append(bloco(f"Q{i} — {fase}", msg="\n".join(x[0] for x in l)))
    except psycopg2.Error as e:
        blocos.append(bloco("Erro", msg=erro_txt(e), ok=False))
    finally:
        conn.rollback()
        with conn.cursor() as cur:
            try:
                cur.execute("ANALYZE consulta; ANALYZE tratamento_realizado")
                conn.commit()
            except psycopg2.Error:
                conn.rollback()
        conn.close()
    return blocos


@app.route("/otimizacao", methods=["GET", "POST"])
def otimizacao():
    blocos = otimizacao_blocos() if request.method == "POST" else []
    corpo = ("<p>Entrar como <b>neondb_owner</b>. Gera 60 000 consultas, mede sem e com índices e faz ROLLBACK. "
             "Demora algum tempo e bloqueia as tabelas enquanto corre.</p>" + botao("correr", "1", "Correr EXPLAIN ANALYZE"))
    return pagina("Otimização (componente F)", corpo, blocos)


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=5000)
