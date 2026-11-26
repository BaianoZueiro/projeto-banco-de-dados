# Roteiro de apresentação - aproximadamente 7 minutos

## 1. Problema e objetivo - 40 segundos

> O ClinicFlow foi criado para organizar a operação de uma clínica
> terapêutica. O sistema armazena pacientes, terapeutas, salas, sessões e
> prontuários. O foco do projeto é mostrar como regras importantes podem ser
> garantidas pelo próprio banco de dados.

## 2. Modelagem - 1 minuto

Abra o diagrama de `docs/modelagem.md` e explique:

- paciente, terapeuta e sala se relacionam por meio da sessão;
- cada sessão pode possuir no máximo um prontuário;
- alterações de prontuário são registradas em auditoria;
- chaves estrangeiras, `CHECK`, `UNIQUE` e índices preservam integridade e
  ajudam o desempenho.

## 3. Views - 1 minuto e 20 segundos

Execute:

```sql
SET search_path TO clinicflow, public;

SELECT *
FROM vw_agenda_sessoes
ORDER BY data_hora;
```

Explique que a View reúne cinco tabelas e entrega uma consulta simples para a
recepção. Depois mostre a análise mensal:

```sql
SELECT *
FROM vw_indicadores_mensais
ORDER BY mes;
```

Comente que essa View utiliza CTE, `GROUP BY`, `FILTER`, soma e percentual.

## 4. Trigger - 1 minuto e 30 segundos

Mostre a função `fn_impedir_conflito_agenda` e a trigger correspondente.
Explique os quatro pontos estudados em aula:

- evento: INSERT ou UPDATE em `sessoes`;
- momento: BEFORE;
- granularidade: FOR EACH ROW;
- ação: rejeitar sobreposição de terapeuta ou sala.

Execute o Teste 3 de `sql/02_testes.sql`. A mensagem esperada é:

```text
PASSOU - trigger impediu conflito de agenda
```

Também cite a trigger de auditoria, que registra INSERT, UPDATE e DELETE com os
dados anteriores e novos em JSON.

## 5. Stored Procedure - 1 minuto e 30 segundos

Mostre `sp_concluir_sessao`. Explique que uma única chamada:

1. trava e confere a sessão;
2. valida o status;
3. altera para `realizada`;
4. cria o prontuário;
5. aciona automaticamente a auditoria.

Execute dentro de uma transação para não manter a demonstração:

```sql
BEGIN;

CALL sp_concluir_sessao(
    4,
    'Paciente compareceu e apresentou evolucao positiva no tratamento.'
);

SELECT sessao_id, status, anotacoes
FROM vw_agenda_sessoes
WHERE sessao_id = 4;

ROLLBACK;
```

## 6. Testes e encerramento - 1 minuto

Mostre que `sql/02_testes.sql` verifica:

- as três Views;
- atualização automática da data e hora;
- bloqueio de conflito de agenda;
- validação de prontuário;
- auditoria dos três eventos;
- as três Stored Procedures;
- o inventário final dos objetos.

> O projeto atende ao requisito obrigatório de Views e também utiliza Triggers
> e Stored Procedures. As regras ficam centralizadas no PostgreSQL, portanto
> continuam válidas mesmo que futuramente a clínica utilize outra aplicação.

## Perguntas prováveis

**Por que usar trigger?**  
Para garantir regras automáticas independentemente da aplicação que altere o
banco.

**Por que a auditoria não possui chave estrangeira para prontuários?**  
Porque ela precisa manter o histórico mesmo depois que um prontuário for
excluído.

**Por que usar procedure para concluir a sessão?**  
Porque a mudança de status e a criação do prontuário precisam acontecer juntas.
Se uma etapa falhar, a transação inteira é desfeita.

**Os testes alteram os dados?**  
Não. As alterações de teste ficam dentro de transações encerradas com
`ROLLBACK`.

