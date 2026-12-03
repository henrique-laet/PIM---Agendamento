-- VitaCare - Testes dos triggers, views e procedures
\set ON_ERROR_STOP off
\echo '== Preparação: usuário e paciente de teste'
INSERT INTO usuarios (nome, email, senha_hash, perfil) VALUES ('Maria Teste', 'maria@teste.com', 'x', 'paciente');
INSERT INTO pacientes (usuario_id, cpf) SELECT id, '52998224725' FROM usuarios WHERE email = 'maria@teste.com';

\echo '== T01 sp_agendar_consulta em horário livre (esperado: aceito)'
CALL sp_agendar_consulta(1, 1, NULL);

\echo '== T02 sp_agendar_consulta no mesmo horário (esperado: recusado)'
CALL sp_agendar_consulta(1, 1, NULL);

\echo '== T03 trigger: horário de outro médico (esperado: recusado)'
INSERT INTO agendamentos (paciente_id, medico_id, horario_id)
SELECT 1, 2, h.id FROM horarios_disponiveis h WHERE h.medico_id = 1 AND h.id <> 1 LIMIT 1;

\echo '== T04 trigger: horário no passado (esperado: recusado)'
INSERT INTO horarios_disponiveis (medico_id, data_hora) VALUES (1, NOW() - INTERVAL '1 day');
INSERT INTO agendamentos (paciente_id, medico_id, horario_id)
SELECT 1, 1, id FROM horarios_disponiveis WHERE data_hora < NOW();

\echo '== T05 sp_remarcar_consulta para horário livre do mesmo médico (esperado: aceito)'
CALL sp_remarcar_consulta(1, 2);
SELECT id, horario_id, status FROM agendamentos WHERE id = 1;

\echo '== T06 após remarcar, horário antigo (1) livre e novo (2) reservado'
SELECT horario_id, (horario_id IN (SELECT horario_id FROM vw_horarios_livres)) AS livre
  FROM (VALUES (1), (2)) AS t(horario_id);

\echo '== T07 outro paciente tenta o novo horário (esperado: recusado)'
INSERT INTO usuarios (nome, email, senha_hash, perfil) VALUES ('João Teste', 'joao@teste.com', 'x', 'paciente');
INSERT INTO pacientes (usuario_id, cpf) SELECT id, '11144477735' FROM usuarios WHERE email = 'joao@teste.com';
CALL sp_agendar_consulta(2, 2, NULL);

\echo '== T08 remarcar para horário de outro médico (esperado: recusado)'
SELECT id AS h_outro FROM horarios_disponiveis WHERE medico_id = 2 ORDER BY id LIMIT 1 \gset
CALL sp_remarcar_consulta(1, :h_outro);

\echo '== T09 view vw_agenda_ativa'
SELECT agendamento_id, paciente, medico, especialidade, status FROM vw_agenda_ativa;

\echo '== T10 sp_cancelar_consulta (esperado: aceito) e cancelar de novo (esperado: recusado)'
CALL sp_cancelar_consulta(1);
CALL sp_cancelar_consulta(1);

\echo '== T11 remarcar consulta cancelada (esperado: recusado)'
CALL sp_remarcar_consulta(1, 3);

\echo '== T12 view vw_estatisticas_medico (médico 1)'
SELECT medico, total, agendadas, canceladas, concluidas FROM vw_estatisticas_medico WHERE medico_id = 1;

\echo '== T13 auditoria registrada pelo trigger'
SELECT agendamento_id, operacao, status_antigo, status_novo, horario_antigo, horario_novo FROM auditoria_agendamentos ORDER BY id;

\echo '== Catálogo: objetos criados'
SELECT 'trigger' AS tipo, tgname AS nome FROM pg_trigger WHERE NOT tgisinternal
UNION ALL SELECT 'view', viewname FROM pg_views WHERE schemaname = 'public'
UNION ALL SELECT 'procedure', proname FROM pg_proc WHERE prokind = 'p' AND pronamespace = 'public'::regnamespace
ORDER BY 1, 2;
