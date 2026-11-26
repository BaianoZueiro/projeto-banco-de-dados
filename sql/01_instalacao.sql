-- ============================================================================
-- PROJETO FINAL - BANCO DE DADOS II
-- CLINICFLOW: GESTAO DE CLINICA TERAPEUTICA
-- SGBD: PostgreSQL 11+
--
-- Conteudos aplicados:
--   1. Views (obrigatorio)
--   2. Triggers e funcoes de trigger
--   3. Stored Procedures
--   4. Joins, CTEs, agregacoes, constraints e indices
--
-- ATENCAO: este arquivo recria somente o schema clinicflow.
-- ============================================================================

DROP SCHEMA IF EXISTS clinicflow CASCADE;
CREATE SCHEMA clinicflow;
SET search_path TO clinicflow, public;

-- ============================================================================
-- 1. TABELAS E RESTRICOES
-- ============================================================================

CREATE TABLE pacientes (
    id              INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome            VARCHAR(120) NOT NULL,
    cpf             VARCHAR(14) NOT NULL UNIQUE,
    telefone        VARCHAR(20),
    email           VARCHAR(150) UNIQUE,
    data_nascimento DATE,
    ativo           BOOLEAN NOT NULL DEFAULT TRUE,
    criado_em       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_paciente_nome
        CHECK (char_length(trim(nome)) >= 3)
);

CREATE TABLE terapeutas (
    id                    INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome                  VARCHAR(120) NOT NULL,
    especialidade         VARCHAR(100) NOT NULL,
    registro_profissional VARCHAR(30) NOT NULL UNIQUE,
    telefone              VARCHAR(20),
    email                 VARCHAR(150) UNIQUE,
    ativo                 BOOLEAN NOT NULL DEFAULT TRUE,
    criado_em             TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_terapeuta_nome
        CHECK (char_length(trim(nome)) >= 3)
);

CREATE TABLE salas (
    id           INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nome         VARCHAR(60) NOT NULL UNIQUE,
    localizacao  VARCHAR(120) NOT NULL,
    capacidade   INTEGER NOT NULL DEFAULT 2,
    acessivel    BOOLEAN NOT NULL DEFAULT FALSE,
    ativa        BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT chk_sala_capacidade
        CHECK (capacidade > 0)
);

CREATE TABLE sessoes (
    id               INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    paciente_id      INTEGER NOT NULL,
    terapeuta_id     INTEGER NOT NULL,
    sala_id          INTEGER NOT NULL,
    data_hora        TIMESTAMP NOT NULL,
    duracao_minutos  INTEGER NOT NULL DEFAULT 50,
    status           VARCHAR(20) NOT NULL DEFAULT 'agendada',
    valor            NUMERIC(10, 2) NOT NULL,
    observacao       VARCHAR(500),
    criado_em        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_sessao_paciente
        FOREIGN KEY (paciente_id) REFERENCES pacientes (id),
    CONSTRAINT fk_sessao_terapeuta
        FOREIGN KEY (terapeuta_id) REFERENCES terapeutas (id),
    CONSTRAINT fk_sessao_sala
        FOREIGN KEY (sala_id) REFERENCES salas (id),
    CONSTRAINT chk_sessao_duracao
        CHECK (duracao_minutos BETWEEN 30 AND 180),
    CONSTRAINT chk_sessao_valor
        CHECK (valor >= 0),
    CONSTRAINT chk_sessao_status
        CHECK (status IN ('agendada', 'realizada', 'cancelada'))
);

CREATE TABLE prontuarios (
    id            INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sessao_id     INTEGER NOT NULL UNIQUE,
    anotacoes     TEXT NOT NULL,
    criado_em     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    atualizado_em TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_prontuario_sessao
        FOREIGN KEY (sessao_id) REFERENCES sessoes (id),
    CONSTRAINT chk_prontuario_anotacoes
        CHECK (char_length(trim(anotacoes)) >= 10)
);

CREATE TABLE auditoria_prontuarios (
    id                 BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    prontuario_id      INTEGER NOT NULL,
    operacao           VARCHAR(10) NOT NULL,
    usuario_banco      VARCHAR(100) NOT NULL,
    data_hora          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    dados_anteriores   JSONB,
    dados_novos        JSONB,
    CONSTRAINT chk_auditoria_operacao
        CHECK (operacao IN ('INSERT', 'UPDATE', 'DELETE'))
);

-- Os indices apoiam as buscas de agenda e de historico.
CREATE INDEX idx_sessoes_terapeuta_data
    ON sessoes (terapeuta_id, data_hora);

CREATE INDEX idx_sessoes_sala_data
    ON sessoes (sala_id, data_hora);

CREATE INDEX idx_sessoes_paciente_data
    ON sessoes (paciente_id, data_hora DESC);

CREATE INDEX idx_auditoria_prontuario_data
    ON auditoria_prontuarios (prontuario_id, data_hora DESC);

-- ============================================================================
-- 2. FUNCOES DE TRIGGER E TRIGGERS
-- ============================================================================

-- 2.1 Exemplo estudado em aula: registra automaticamente a ultima atualizacao.
CREATE OR REPLACE FUNCTION fn_atualizar_data_hora()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.atualizado_em := CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sessoes_atualizar_data_hora
BEFORE UPDATE ON sessoes
FOR EACH ROW
EXECUTE FUNCTION fn_atualizar_data_hora();

CREATE TRIGGER trg_prontuarios_atualizar_data_hora
BEFORE UPDATE ON prontuarios
FOR EACH ROW
EXECUTE FUNCTION fn_atualizar_data_hora();

-- 2.2 Impede que terapeuta ou sala tenham sessoes simultaneas.
CREATE OR REPLACE FUNCTION fn_impedir_conflito_agenda()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_fim_nova_sessao TIMESTAMP;
BEGIN
    -- Sessoes canceladas nao ocupam a agenda.
    IF NEW.status = 'cancelada' THEN
        RETURN NEW;
    END IF;

    v_fim_nova_sessao :=
        NEW.data_hora + (NEW.duracao_minutos * INTERVAL '1 minute');

    IF EXISTS (
        SELECT 1
        FROM sessoes AS s
        WHERE s.terapeuta_id = NEW.terapeuta_id
          AND s.status IN ('agendada', 'realizada')
          AND s.id <> COALESCE(NEW.id, 0)
          AND s.data_hora < v_fim_nova_sessao
          AND s.data_hora
                + (s.duracao_minutos * INTERVAL '1 minute') > NEW.data_hora
    ) THEN
        RAISE EXCEPTION
            'Conflito de agenda: terapeuta % ja possui sessao nesse intervalo',
            NEW.terapeuta_id
            USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM sessoes AS s
        WHERE s.sala_id = NEW.sala_id
          AND s.status IN ('agendada', 'realizada')
          AND s.id <> COALESCE(NEW.id, 0)
          AND s.data_hora < v_fim_nova_sessao
          AND s.data_hora
                + (s.duracao_minutos * INTERVAL '1 minute') > NEW.data_hora
    ) THEN
        RAISE EXCEPTION
            'Conflito de agenda: sala % ja esta ocupada nesse intervalo',
            NEW.sala_id
            USING ERRCODE = 'P0001';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sessoes_impedir_conflito
BEFORE INSERT OR UPDATE OF terapeuta_id, sala_id, data_hora,
    duracao_minutos, status
ON sessoes
FOR EACH ROW
EXECUTE FUNCTION fn_impedir_conflito_agenda();

-- 2.3 So permite prontuario quando a sessao foi realizada.
CREATE OR REPLACE FUNCTION fn_validar_prontuario()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_status sessoes.status%TYPE;
BEGIN
    SELECT status
    INTO v_status
    FROM sessoes
    WHERE id = NEW.sessao_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sessao % nao encontrada', NEW.sessao_id
            USING ERRCODE = 'P0001';
    END IF;

    IF v_status <> 'realizada' THEN
        RAISE EXCEPTION
            'Prontuario rejeitado: sessao % esta com status "%"',
            NEW.sessao_id,
            v_status
            USING ERRCODE = 'P0001';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_prontuarios_validar
BEFORE INSERT OR UPDATE OF sessao_id ON prontuarios
FOR EACH ROW
EXECUTE FUNCTION fn_validar_prontuario();

-- 2.4 Mantem o historico de INSERT, UPDATE e DELETE em JSONB.
CREATE OR REPLACE FUNCTION fn_auditar_prontuarios()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO auditoria_prontuarios (
            prontuario_id,
            operacao,
            usuario_banco,
            dados_anteriores,
            dados_novos
        ) VALUES (
            NEW.id,
            TG_OP,
            CURRENT_USER,
            NULL,
            to_jsonb(NEW)
        );
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO auditoria_prontuarios (
            prontuario_id,
            operacao,
            usuario_banco,
            dados_anteriores,
            dados_novos
        ) VALUES (
            NEW.id,
            TG_OP,
            CURRENT_USER,
            to_jsonb(OLD),
            to_jsonb(NEW)
        );
        RETURN NEW;
    ELSE
        INSERT INTO auditoria_prontuarios (
            prontuario_id,
            operacao,
            usuario_banco,
            dados_anteriores,
            dados_novos
        ) VALUES (
            OLD.id,
            TG_OP,
            CURRENT_USER,
            to_jsonb(OLD),
            NULL
        );
        RETURN OLD;
    END IF;
END;
$$;

CREATE TRIGGER trg_prontuarios_auditar
AFTER INSERT OR UPDATE OR DELETE ON prontuarios
FOR EACH ROW
EXECUTE FUNCTION fn_auditar_prontuarios();

-- ============================================================================
-- 3. STORED PROCEDURES
-- ============================================================================

-- 3.1 Centraliza a criacao de um agendamento.
CREATE OR REPLACE PROCEDURE sp_agendar_sessao (
    IN  p_paciente_id     INTEGER,
    IN  p_terapeuta_id    INTEGER,
    IN  p_sala_id         INTEGER,
    IN  p_data_hora       TIMESTAMP,
    IN  p_duracao_minutos INTEGER,
    IN  p_valor           NUMERIC,
    INOUT p_sessao_id     INTEGER
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pacientes WHERE id = p_paciente_id AND ativo
    ) THEN
        RAISE EXCEPTION 'Paciente % inexistente ou inativo', p_paciente_id
            USING ERRCODE = 'P0001';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM terapeutas WHERE id = p_terapeuta_id AND ativo
    ) THEN
        RAISE EXCEPTION 'Terapeuta % inexistente ou inativo', p_terapeuta_id
            USING ERRCODE = 'P0001';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM salas WHERE id = p_sala_id AND ativa
    ) THEN
        RAISE EXCEPTION 'Sala % inexistente ou inativa', p_sala_id
            USING ERRCODE = 'P0001';
    END IF;

    IF p_duracao_minutos NOT BETWEEN 30 AND 180 THEN
        RAISE EXCEPTION 'Duracao deve estar entre 30 e 180 minutos'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_valor < 0 THEN
        RAISE EXCEPTION 'Valor da sessao nao pode ser negativo'
            USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO sessoes (
        paciente_id,
        terapeuta_id,
        sala_id,
        data_hora,
        duracao_minutos,
        status,
        valor
    ) VALUES (
        p_paciente_id,
        p_terapeuta_id,
        p_sala_id,
        p_data_hora,
        p_duracao_minutos,
        'agendada',
        p_valor
    )
    RETURNING id INTO p_sessao_id;

    RAISE NOTICE 'Sessao % agendada com sucesso', p_sessao_id;
END;
$$;

-- 3.2 Conclui a sessao e cria o prontuario na mesma transacao.
CREATE OR REPLACE PROCEDURE sp_concluir_sessao (
    IN p_sessao_id INTEGER,
    IN p_anotacoes TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status sessoes.status%TYPE;
BEGIN
    SELECT status
    INTO v_status
    FROM sessoes
    WHERE id = p_sessao_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sessao % nao encontrada', p_sessao_id
            USING ERRCODE = 'P0001';
    END IF;

    IF v_status <> 'agendada' THEN
        RAISE EXCEPTION
            'Somente sessao agendada pode ser concluida; status atual: %',
            v_status
            USING ERRCODE = 'P0001';
    END IF;

    IF char_length(trim(p_anotacoes)) < 10 THEN
        RAISE EXCEPTION 'Prontuario deve ter pelo menos 10 caracteres'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE sessoes
    SET status = 'realizada'
    WHERE id = p_sessao_id;

    INSERT INTO prontuarios (sessao_id, anotacoes)
    VALUES (p_sessao_id, p_anotacoes);

    RAISE NOTICE 'Sessao % concluida e prontuario criado', p_sessao_id;
END;
$$;

-- 3.3 Cancela somente sessoes que ainda estao agendadas.
CREATE OR REPLACE PROCEDURE sp_cancelar_sessao (
    IN p_sessao_id INTEGER,
    IN p_motivo     VARCHAR(500)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status sessoes.status%TYPE;
BEGIN
    SELECT status
    INTO v_status
    FROM sessoes
    WHERE id = p_sessao_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sessao % nao encontrada', p_sessao_id
            USING ERRCODE = 'P0001';
    END IF;

    IF v_status <> 'agendada' THEN
        RAISE EXCEPTION
            'Somente sessao agendada pode ser cancelada; status atual: %',
            v_status
            USING ERRCODE = 'P0001';
    END IF;

    IF char_length(trim(p_motivo)) < 5 THEN
        RAISE EXCEPTION 'Informe um motivo de cancelamento valido'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE sessoes
    SET status = 'cancelada',
        observacao = concat_ws(' | ', observacao, 'Cancelamento: ' || p_motivo)
    WHERE id = p_sessao_id;

    RAISE NOTICE 'Sessao % cancelada', p_sessao_id;
END;
$$;

-- ============================================================================
-- 4. VIEWS
-- ============================================================================

-- 4.1 View principal: agenda completa, pronta para consulta ou relatorio.
CREATE OR REPLACE VIEW vw_agenda_sessoes AS
SELECT
    s.id AS sessao_id,
    s.data_hora,
    s.data_hora + (s.duracao_minutos * INTERVAL '1 minute')
        AS termino_previsto,
    s.duracao_minutos,
    s.status,
    s.valor,
    p.id AS paciente_id,
    p.nome AS paciente,
    p.telefone AS telefone_paciente,
    t.id AS terapeuta_id,
    t.nome AS terapeuta,
    t.especialidade,
    sa.id AS sala_id,
    sa.nome AS sala,
    sa.localizacao,
    pr.id AS prontuario_id,
    pr.anotacoes
FROM sessoes AS s
INNER JOIN pacientes AS p
        ON p.id = s.paciente_id
INNER JOIN terapeutas AS t
        ON t.id = s.terapeuta_id
INNER JOIN salas AS sa
        ON sa.id = s.sala_id
LEFT JOIN prontuarios AS pr
       ON pr.sessao_id = s.id;

COMMENT ON VIEW vw_agenda_sessoes IS
    'Agenda consolidada com paciente, terapeuta, sala e prontuario.';

-- 4.2 Historico clinico por paciente.
CREATE OR REPLACE VIEW vw_historico_pacientes AS
SELECT
    p.id AS paciente_id,
    p.nome AS paciente,
    p.cpf,
    s.id AS sessao_id,
    s.data_hora,
    s.status,
    t.nome AS terapeuta,
    t.especialidade,
    pr.anotacoes,
    pr.atualizado_em AS prontuario_atualizado_em
FROM pacientes AS p
INNER JOIN sessoes AS s
        ON s.paciente_id = p.id
INNER JOIN terapeutas AS t
        ON t.id = s.terapeuta_id
LEFT JOIN prontuarios AS pr
       ON pr.sessao_id = s.id;

COMMENT ON VIEW vw_historico_pacientes IS
    'Historico cronologico das sessoes e prontuarios de cada paciente.';

-- 4.3 Indicadores por mes. A CTE deixa o calculo organizado e reutilizavel.
CREATE OR REPLACE VIEW vw_indicadores_mensais AS
WITH resumo AS (
    SELECT
        date_trunc('month', data_hora)::DATE AS mes,
        COUNT(*) AS total_sessoes,
        COUNT(*) FILTER (WHERE status = 'realizada') AS realizadas,
        COUNT(*) FILTER (WHERE status = 'agendada') AS agendadas,
        COUNT(*) FILTER (WHERE status = 'cancelada') AS canceladas,
        COALESCE(
            SUM(valor) FILTER (WHERE status = 'realizada'),
            0
        ) AS receita_realizada
    FROM sessoes
    GROUP BY date_trunc('month', data_hora)::DATE
)
SELECT
    mes,
    total_sessoes,
    realizadas,
    agendadas,
    canceladas,
    receita_realizada,
    ROUND(
        100.0 * realizadas / NULLIF(total_sessoes, 0),
        2
    ) AS percentual_realizadas
FROM resumo;

COMMENT ON VIEW vw_indicadores_mensais IS
    'Indicadores mensais de volume, status e receita das sessoes.';

-- ============================================================================
-- 5. DADOS DE DEMONSTRACAO
-- ============================================================================

INSERT INTO pacientes (
    nome,
    cpf,
    telefone,
    email,
    data_nascimento
) VALUES
    ('Ana Souza', '111.111.111-11', '(11) 99999-1111',
     'ana.souza@email.com', DATE '1990-04-12'),
    ('Bruno Lima', '222.222.222-22', '(11) 99999-2222',
     'bruno.lima@email.com', DATE '1985-09-23'),
    ('Camila Rocha', '333.333.333-33', '(11) 99999-3333',
     'camila.rocha@email.com', DATE '1998-02-07'),
    ('Daniel Martins', '444.444.444-44', '(11) 99999-4444',
     'daniel.martins@email.com', DATE '1979-12-15');

INSERT INTO terapeutas (
    nome,
    especialidade,
    registro_profissional,
    telefone,
    email
) VALUES
    ('Carla Mendes', 'Psicologia clinica', 'CRP-001',
     '(11) 98888-1001', 'carla@clinicflow.com'),
    ('Diego Alves', 'Terapia cognitivo-comportamental', 'CRP-002',
     '(11) 98888-1002', 'diego@clinicflow.com'),
    ('Elisa Prado', 'Terapia familiar', 'CRP-003',
     '(11) 98888-1003', 'elisa@clinicflow.com');

INSERT INTO salas (nome, localizacao, capacidade, acessivel) VALUES
    ('Sala Azul', '1o andar', 3, TRUE),
    ('Sala Verde', '2o andar', 2, FALSE),
    ('Sala Familia', 'Terreo', 6, TRUE);

-- As sessoes de exemplo nao possuem sobreposicao.
INSERT INTO sessoes (
    paciente_id,
    terapeuta_id,
    sala_id,
    data_hora,
    duracao_minutos,
    status,
    valor,
    observacao
) VALUES
    (1, 1, 1, TIMESTAMP '2026-11-03 09:00:00', 50,
     'realizada', 160.00, 'Primeira consulta'),
    (2, 2, 2, TIMESTAMP '2026-11-04 10:00:00', 50,
     'realizada', 180.00, NULL),
    (3, 3, 3, TIMESTAMP '2026-11-05 14:00:00', 80,
     'realizada', 240.00, 'Sessao familiar'),
    (1, 1, 1, TIMESTAMP '2026-12-01 09:00:00', 50,
     'agendada', 160.00, NULL),
    (4, 2, 2, TIMESTAMP '2026-12-01 10:00:00', 50,
     'agendada', 180.00, NULL),
    (2, 3, 3, TIMESTAMP '2026-12-02 15:00:00', 80,
     'cancelada', 240.00, 'Paciente solicitou reagendamento');

-- A trigger permite estes registros porque as sessoes estao realizadas.
-- Cada INSERT tambem gera automaticamente uma linha de auditoria.
INSERT INTO prontuarios (sessao_id, anotacoes) VALUES
    (1, 'Paciente relatou ansiedade leve e respondeu bem ao acolhimento inicial.'),
    (2, 'Foram trabalhadas estrategias de organizacao e higiene do sono.');

-- ============================================================================
-- 6. CONFIRMACAO DA INSTALACAO
-- ============================================================================

SELECT
    'INSTALACAO CONCLUIDA' AS resultado,
    COUNT(*) AS sessoes_carregadas
FROM sessoes;

SELECT *
FROM vw_agenda_sessoes
ORDER BY data_hora;
