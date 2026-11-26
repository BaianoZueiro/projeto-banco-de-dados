-- ============================================================================
-- TESTES AUTOMATIZADOS - CLINICFLOW
-- Execute depois de 01_instalacao.sql.
--
-- Os testes que alteram dados usam transacoes e terminam em ROLLBACK.
-- Se uma regra nao funcionar, o script interrompe com a mensagem FALHOU.
-- ============================================================================

SET search_path TO clinicflow, public;

-- ============================================================================
-- TESTE 1: VIEWS
-- ============================================================================

DO $$
DECLARE
    v_total_agenda INTEGER;
    v_total_historico INTEGER;
    v_total_meses INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_total_agenda FROM vw_agenda_sessoes;
    SELECT COUNT(*) INTO v_total_historico FROM vw_historico_pacientes;
    SELECT COUNT(*) INTO v_total_meses FROM vw_indicadores_mensais;

    IF v_total_agenda <> 6 THEN
        RAISE EXCEPTION
            'FALHOU - view da agenda deveria ter 6 sessoes, encontrou %',
            v_total_agenda;
    END IF;

    IF v_total_historico <> 6 OR v_total_meses <> 2 THEN
        RAISE EXCEPTION
            'FALHOU - views de historico ou indicadores com quantidade inesperada';
    END IF;

    RAISE NOTICE 'PASSOU - as tres views retornaram os dados esperados';
END;
$$;

SELECT *
FROM vw_indicadores_mensais
ORDER BY mes;

-- ============================================================================
-- TESTE 2: TRIGGER DE DATA/HORA DE ATUALIZACAO
-- ============================================================================

BEGIN;

UPDATE sessoes
SET observacao = 'Alteracao temporaria para teste',
    atualizado_em = TIMESTAMP '2000-01-01 00:00:00'
WHERE id = 4;

DO $$
DECLARE
    v_atualizado_em TIMESTAMP;
BEGIN
    SELECT atualizado_em
    INTO v_atualizado_em
    FROM sessoes
    WHERE id = 4;

    IF v_atualizado_em <= TIMESTAMP '2026-01-01 00:00:00' THEN
        RAISE EXCEPTION
            'FALHOU - trigger nao substituiu a data/hora de atualizacao';
    END IF;

    RAISE NOTICE 'PASSOU - trigger atualizou data/hora automaticamente';
END;
$$;

ROLLBACK;

-- ============================================================================
-- TESTE 3: TRIGGER DE CONFLITO DE AGENDA
-- A sessao 4 ocupa terapeuta 1 e sala 1 das 09:00 as 09:50.
-- O teste tenta criar outra sessao iniciando as 09:30.
-- ============================================================================

DO $$
DECLARE
    v_bloqueou BOOLEAN := FALSE;
BEGIN
    BEGIN
        INSERT INTO sessoes (
            paciente_id,
            terapeuta_id,
            sala_id,
            data_hora,
            duracao_minutos,
            status,
            valor
        ) VALUES (
            2,
            1,
            2,
            TIMESTAMP '2026-12-01 09:30:00',
            50,
            'agendada',
            170.00
        );
    EXCEPTION
        WHEN SQLSTATE 'P0001' THEN
            v_bloqueou := TRUE;
            RAISE NOTICE 'Bloqueio esperado: %', SQLERRM;
    END;

    IF NOT v_bloqueou THEN
        RAISE EXCEPTION
            'FALHOU - trigger aceitou conflito de horario do terapeuta';
    END IF;

    RAISE NOTICE 'PASSOU - trigger impediu conflito de agenda';
END;
$$;

-- Confirma que a tentativa rejeitada nao deixou registro.
SELECT
    CASE
        WHEN COUNT(*) = 0 THEN 'PASSOU'
        ELSE 'FALHOU'
    END AS resultado_conflito
FROM sessoes
WHERE data_hora = TIMESTAMP '2026-12-01 09:30:00';

-- ============================================================================
-- TESTE 4: TRIGGER DE VALIDACAO DE PRONTUARIO
-- A sessao 4 esta agendada; o prontuario deve ser rejeitado.
-- ============================================================================

DO $$
DECLARE
    v_bloqueou BOOLEAN := FALSE;
BEGIN
    BEGIN
        INSERT INTO prontuarios (sessao_id, anotacoes)
        VALUES (4, 'Este prontuario nao deveria ser criado pelo teste.');
    EXCEPTION
        WHEN SQLSTATE 'P0001' THEN
            v_bloqueou := TRUE;
            RAISE NOTICE 'Bloqueio esperado: %', SQLERRM;
    END;

    IF NOT v_bloqueou THEN
        RAISE EXCEPTION
            'FALHOU - trigger aceitou prontuario de sessao nao realizada';
    END IF;

    RAISE NOTICE 'PASSOU - trigger validou o status antes do prontuario';
END;
$$;

-- ============================================================================
-- TESTE 5: TRIGGER DE AUDITORIA
-- Usa a sessao 3, realizada e ainda sem prontuario.
-- ============================================================================

BEGIN;

DO $$
DECLARE
    v_prontuario_id INTEGER;
    v_insert INTEGER;
    v_update INTEGER;
    v_delete INTEGER;
BEGIN
    INSERT INTO prontuarios (sessao_id, anotacoes)
    VALUES (3, 'Registro temporario criado para testar toda a auditoria.')
    RETURNING id INTO v_prontuario_id;

    UPDATE prontuarios
    SET anotacoes = 'Registro temporario alterado para validar o evento UPDATE.'
    WHERE id = v_prontuario_id;

    DELETE FROM prontuarios
    WHERE id = v_prontuario_id;

    SELECT COUNT(*) FILTER (WHERE operacao = 'INSERT'),
           COUNT(*) FILTER (WHERE operacao = 'UPDATE'),
           COUNT(*) FILTER (WHERE operacao = 'DELETE')
    INTO v_insert, v_update, v_delete
    FROM auditoria_prontuarios
    WHERE prontuario_id = v_prontuario_id;

    IF v_insert <> 1 OR v_update <> 1 OR v_delete <> 1 THEN
        RAISE EXCEPTION
            'FALHOU - auditoria esperava INSERT/UPDATE/DELETE = 1/1/1, obteve %/%/%',
            v_insert,
            v_update,
            v_delete;
    END IF;

    RAISE NOTICE 'PASSOU - auditoria registrou INSERT, UPDATE e DELETE';
END;
$$;

ROLLBACK;

-- ============================================================================
-- TESTE 6: PROCEDURE DE AGENDAMENTO
-- O parametro NULL corresponde ao INOUT p_sessao_id no CALL pelo DBeaver.
-- ============================================================================

BEGIN;

CALL sp_agendar_sessao(
    1,
    2,
    1,
    TIMESTAMP '2026-12-08 16:00:00',
    50,
    180.00,
    NULL
);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM sessoes
        WHERE paciente_id = 1
          AND terapeuta_id = 2
          AND data_hora = TIMESTAMP '2026-12-08 16:00:00'
          AND status = 'agendada'
    ) THEN
        RAISE EXCEPTION 'FALHOU - procedure nao criou o agendamento';
    END IF;

    RAISE NOTICE 'PASSOU - procedure criou o agendamento';
END;
$$;

ROLLBACK;

-- ============================================================================
-- TESTE 7: PROCEDURE DE CONCLUSAO
-- A sessao 4 comeca como agendada. A procedure deve mudar o status,
-- criar o prontuario e acionar a auditoria.
-- ============================================================================

BEGIN;

CALL sp_concluir_sessao(
    4,
    'Paciente compareceu e apresentou evolucao positiva no tratamento.'
);

DO $$
DECLARE
    v_status VARCHAR(20);
    v_prontuarios INTEGER;
    v_auditorias INTEGER;
BEGIN
    SELECT status INTO v_status FROM sessoes WHERE id = 4;
    SELECT COUNT(*) INTO v_prontuarios FROM prontuarios WHERE sessao_id = 4;
    SELECT COUNT(*)
    INTO v_auditorias
    FROM auditoria_prontuarios AS a
    INNER JOIN prontuarios AS p
            ON p.id = a.prontuario_id
    WHERE p.sessao_id = 4
      AND a.operacao = 'INSERT';

    IF v_status <> 'realizada'
       OR v_prontuarios <> 1
       OR v_auditorias <> 1 THEN
        RAISE EXCEPTION
            'FALHOU - conclusao nao atualizou sessao, prontuario e auditoria';
    END IF;

    RAISE NOTICE
        'PASSOU - conclusao atualizou sessao, prontuario e auditoria';
END;
$$;

ROLLBACK;

-- ============================================================================
-- TESTE 8: PROCEDURE DE CANCELAMENTO
-- A sessao 5 comeca como agendada.
-- ============================================================================

BEGIN;

CALL sp_cancelar_sessao(5, 'Paciente informou indisponibilidade de horario');

DO $$
DECLARE
    v_status VARCHAR(20);
    v_observacao VARCHAR(500);
BEGIN
    SELECT status, observacao
    INTO v_status, v_observacao
    FROM sessoes
    WHERE id = 5;

    IF v_status <> 'cancelada'
       OR v_observacao NOT LIKE '%indisponibilidade%' THEN
        RAISE EXCEPTION 'FALHOU - procedure nao cancelou corretamente';
    END IF;

    RAISE NOTICE 'PASSOU - procedure cancelou a sessao e registrou o motivo';
END;
$$;

ROLLBACK;

-- ============================================================================
-- TESTE 9: INVENTARIO DOS OBJETOS DO PROJETO
-- ============================================================================

SELECT table_name AS view_criada
FROM information_schema.views
WHERE table_schema = 'clinicflow'
ORDER BY table_name;

SELECT trigger_name AS trigger_criada,
       event_object_table AS tabela
FROM information_schema.triggers
WHERE trigger_schema = 'clinicflow'
ORDER BY trigger_name;

SELECT routine_name AS rotina_criada,
       routine_type AS tipo
FROM information_schema.routines
WHERE routine_schema = 'clinicflow'
ORDER BY routine_type, routine_name;

SELECT 'TODOS OS TESTES FORAM EXECUTADOS' AS resultado_final;
