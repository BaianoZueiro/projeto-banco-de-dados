# Modelagem e dicionário de dados

## Diagrama entidade-relacionamento

```mermaid
erDiagram
    PACIENTES ||--o{ SESSOES : realiza
    TERAPEUTAS ||--o{ SESSOES : atende
    SALAS ||--o{ SESSOES : recebe
    SESSOES ||--o| PRONTUARIOS : gera
    PRONTUARIOS ||--o{ AUDITORIA_PRONTUARIOS : possui

    PACIENTES {
        integer id PK
        varchar nome
        varchar cpf UK
        varchar telefone
        varchar email UK
        date data_nascimento
        boolean ativo
    }

    TERAPEUTAS {
        integer id PK
        varchar nome
        varchar especialidade
        varchar registro_profissional UK
        boolean ativo
    }

    SALAS {
        integer id PK
        varchar nome UK
        varchar localizacao
        integer capacidade
        boolean acessivel
        boolean ativa
    }

    SESSOES {
        integer id PK
        integer paciente_id FK
        integer terapeuta_id FK
        integer sala_id FK
        timestamp data_hora
        integer duracao_minutos
        varchar status
        numeric valor
    }

    PRONTUARIOS {
        integer id PK
        integer sessao_id FK,UK
        text anotacoes
        timestamp criado_em
        timestamp atualizado_em
    }

    AUDITORIA_PRONTUARIOS {
        bigint id PK
        integer prontuario_id
        varchar operacao
        varchar usuario_banco
        timestamp data_hora
        jsonb dados_anteriores
        jsonb dados_novos
    }
```

## Dicionário resumido

| Tabela | Finalidade |
|---|---|
| `pacientes` | Cadastro das pessoas atendidas pela clínica |
| `terapeutas` | Profissionais e suas especialidades |
| `salas` | Espaços físicos disponíveis para atendimento |
| `sessoes` | Agenda e situação de cada atendimento |
| `prontuarios` | Anotações clínicas, no máximo uma por sessão |
| `auditoria_prontuarios` | Histórico automático de inclusão, alteração e exclusão |

## Objetos programáveis

### Views

- `vw_agenda_sessoes`: consolida os dados usados pela recepção;
- `vw_historico_pacientes`: mostra sessões e prontuários por paciente;
- `vw_indicadores_mensais`: usa CTE e agregações para exibir indicadores.

### Triggers

- `trg_sessoes_atualizar_data_hora`: preenche `atualizado_em` em updates;
- `trg_prontuarios_atualizar_data_hora`: faz o mesmo nos prontuários;
- `trg_sessoes_impedir_conflito`: bloqueia sobreposição de sala e terapeuta;
- `trg_prontuarios_validar`: exige que a sessão esteja realizada;
- `trg_prontuarios_auditar`: registra INSERT, UPDATE e DELETE.

### Stored Procedures

- `sp_agendar_sessao`: valida cadastros e cria o agendamento;
- `sp_concluir_sessao`: conclui a sessão e cria o prontuário atomicamente;
- `sp_cancelar_sessao`: cancela a sessão e registra o motivo.

