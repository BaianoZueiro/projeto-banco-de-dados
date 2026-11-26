# ClinicFlow - Projeto Final de Banco de Dados II

Sistema de banco de dados para administrar pacientes, terapeutas, salas,
agendamentos e prontuários de uma clínica terapêutica.

O projeto foi desenvolvido em **PostgreSQL** e aplica os conteúdos estudados
na disciplina com regras de negócio reais, dados de demonstração e testes que
podem ser executados com segurança.

## Conteúdos da disciplina utilizados

| Conteúdo | Aplicação no projeto |
|---|---|
| Views | Agenda completa, histórico do paciente e indicadores mensais |
| Triggers | Atualização automática de data/hora, bloqueio de conflitos, validação de prontuários e auditoria |
| Stored Procedures | Agendamento, conclusão e cancelamento de sessões |
| Junções | Relacionamento entre pacientes, terapeutas, salas, sessões e prontuários |
| CTE e agregações | Indicadores mensais de atendimentos, cancelamentos e receita |
| Constraints e índices | Integridade dos dados e apoio às consultas de agenda |

Assim, o requisito de utilizar no mínimo dois assuntos - sendo Views um deles
- é atendido com **Views, Triggers e Stored Procedures**, além de outros
conteúdos da disciplina.

## Estrutura da entrega

```text
projeto_final_banco_dados_2/
|-- README.md
|-- sql/
|   |-- 01_instalacao.sql
|   `-- 02_testes.sql
`-- docs/
    |-- modelagem.md
    `-- roteiro_apresentacao.md
```

## Requisitos

- PostgreSQL 11 ou superior;
- DBeaver, pgAdmin ou outro cliente SQL;
- permissão para criar schemas no banco escolhido.

Não é necessário criar um banco separado. O projeto utiliza somente o schema
`clinicflow`, evitando conflito com outros trabalhos que estejam no mesmo
banco.

## Como executar no DBeaver

1. Conecte-se a um banco PostgreSQL de testes.
2. Abra `sql/01_instalacao.sql`.
3. Execute o arquivo inteiro com **Alt+X** (Execute SQL Script).
4. Confirme que a consulta final exibiu a agenda de demonstração.
5. Abra `sql/02_testes.sql`.
6. Execute o arquivo inteiro com **Alt+X**.
7. Confira as mensagens `PASSOU` na aba de saída do DBeaver.

O script de instalação sempre recria o schema `clinicflow`. Não use esse nome
para dados importantes. Os testes que alteram dados usam transações e terminam
com `ROLLBACK`, portanto não modificam os dados de demonstração.

## Demonstração rápida

Depois da instalação, estas consultas mostram os principais recursos:

```sql
SET search_path TO clinicflow, public;

-- View obrigatória: agenda completa da clínica.
SELECT * FROM vw_agenda_sessoes ORDER BY data_hora;

-- View com CTE e agregações.
SELECT * FROM vw_indicadores_mensais ORDER BY mes;

-- Procedure: o último argumento INOUT recebe e devolve o id da sessão.
CALL sp_agendar_sessao(
    1,
    2,
    1,
    TIMESTAMP '2026-12-08 16:00:00',
    50,
    180.00,
    NULL
);
```

## Regras de negócio implementadas

- uma sala não pode receber duas sessões em horários sobrepostos;
- um terapeuta não pode atender duas sessões ao mesmo tempo;
- prontuários só podem ser criados para sessões realizadas;
- toda alteração em prontuários gera um registro de auditoria;
- o campo `atualizado_em` das sessões é preenchido automaticamente;
- somente sessões agendadas podem ser concluídas ou canceladas;
- a conclusão de uma sessão e a criação do prontuário ocorrem na mesma
  transação.

## Materiais para apresentação

- `docs/modelagem.md` contém o diagrama e o dicionário resumido dos dados;
- `docs/roteiro_apresentacao.md` contém um roteiro de aproximadamente sete
  minutos, com consultas prontas para demonstrar View, Trigger e Procedure.
