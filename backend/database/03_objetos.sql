-- VitaCare - Triggers, views e procedures (PostgreSQL)
-- Rode depois de 01_schema.sql e 02_seed.sql.

-- Tabela de auditoria (registro de ações sobre agendamentos)
DROP TABLE IF EXISTS auditoria_agendamentos CASCADE;
CREATE TABLE auditoria_agendamentos (
    id              SERIAL PRIMARY KEY,
    agendamento_id  INT         NOT NULL,
    operacao        VARCHAR(10) NOT NULL,
    status_antigo   VARCHAR(20),
    status_novo     VARCHAR(20),
    horario_antigo  INT,
    horario_novo    INT,
    usuario_banco   VARCHAR(60) NOT NULL DEFAULT CURRENT_USER,
    registrado_em   TIMESTAMP   NOT NULL DEFAULT NOW()
);

-- TRIGGER 1: valida o agendamento antes de gravar
CREATE OR REPLACE FUNCTION fn_agendamento_validar() RETURNS TRIGGER AS $$
DECLARE
    v_medico     INT;
    v_data_hora  TIMESTAMP;
    v_disponivel BOOLEAN;
BEGIN
    IF NEW.status <> 'agendada' THEN
        RETURN NEW;
    END IF;

    SELECT medico_id, data_hora, disponivel
      INTO v_medico, v_data_hora, v_disponivel
      FROM horarios_disponiveis WHERE id = NEW.horario_id;

    IF v_medico IS NULL THEN
        RAISE EXCEPTION 'Horário % não existe.', NEW.horario_id;
    END IF;
    IF v_medico <> NEW.medico_id THEN
        RAISE EXCEPTION 'O horário escolhido não pertence a este médico.';
    END IF;
    IF v_data_hora <= NOW() THEN
        RAISE EXCEPTION 'Não é possível agendar em horário passado.';
    END IF;
    IF NOT v_disponivel THEN
        RAISE EXCEPTION 'Horário bloqueado pela clínica.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_agendamento_validar ON agendamentos;
CREATE TRIGGER trg_agendamento_validar
    BEFORE INSERT OR UPDATE OF horario_id, status ON agendamentos
    FOR EACH ROW EXECUTE FUNCTION fn_agendamento_validar();

-- TRIGGER 2: registra toda inclusão, alteração ou exclusão
CREATE OR REPLACE FUNCTION fn_agendamento_auditar() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO auditoria_agendamentos (agendamento_id, operacao, status_novo, horario_novo)
        VALUES (NEW.id, TG_OP, NEW.status, NEW.horario_id);
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO auditoria_agendamentos (agendamento_id, operacao, status_antigo, status_novo, horario_antigo, horario_novo)
        VALUES (NEW.id, TG_OP, OLD.status, NEW.status, OLD.horario_id, NEW.horario_id);
        RETURN NEW;
    ELSE
        INSERT INTO auditoria_agendamentos (agendamento_id, operacao, status_antigo, horario_antigo)
        VALUES (OLD.id, TG_OP, OLD.status, OLD.horario_id);
        RETURN OLD;
    END IF;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_agendamento_auditoria ON agendamentos;
CREATE TRIGGER trg_agendamento_auditoria
    AFTER INSERT OR UPDATE OR DELETE ON agendamentos
    FOR EACH ROW EXECUTE FUNCTION fn_agendamento_auditar();

-- VIEW 1: agenda ativa (consultas marcadas, com nomes)
CREATE OR REPLACE VIEW vw_agenda_ativa AS
SELECT a.id            AS agendamento_id,
       h.data_hora,
       u.nome          AS paciente,
       p.cpf,
       m.nome          AS medico,
       m.crm,
       e.nome          AS especialidade,
       a.status
  FROM agendamentos a
  JOIN pacientes p             ON p.id = a.paciente_id
  JOIN usuarios u              ON u.id = p.usuario_id
  JOIN medicos m               ON m.id = a.medico_id
  JOIN especialidades e        ON e.id = m.especialidade_id
  JOIN horarios_disponiveis h  ON h.id = a.horario_id
 WHERE a.status = 'agendada';

-- VIEW 2: horários livres (sem agendamento ativo e no futuro)
CREATE OR REPLACE VIEW vw_horarios_livres AS
SELECT h.id AS horario_id, h.medico_id, m.nome AS medico, e.nome AS especialidade, h.data_hora
  FROM horarios_disponiveis h
  JOIN medicos m        ON m.id = h.medico_id AND m.ativo
  JOIN especialidades e ON e.id = m.especialidade_id
 WHERE h.disponivel
   AND h.data_hora > NOW()
   AND NOT EXISTS (SELECT 1 FROM agendamentos a
                    WHERE a.horario_id = h.id AND a.status = 'agendada');

-- VIEW 3: estatísticas por médico (visão gerencial)
CREATE OR REPLACE VIEW vw_estatisticas_medico AS
SELECT m.id AS medico_id, m.nome AS medico, e.nome AS especialidade,
       COUNT(a.id)                                         AS total,
       COUNT(a.id) FILTER (WHERE a.status = 'agendada')    AS agendadas,
       COUNT(a.id) FILTER (WHERE a.status = 'cancelada')   AS canceladas,
       COUNT(a.id) FILTER (WHERE a.status = 'concluida')   AS concluidas
  FROM medicos m
  JOIN especialidades e ON e.id = m.especialidade_id
  LEFT JOIN agendamentos a ON a.medico_id = m.id
 GROUP BY m.id, m.nome, e.nome;

-- PROCEDURE 1: agendar consulta
CREATE OR REPLACE PROCEDURE sp_agendar_consulta(
    p_paciente_id INT, p_horario_id INT, INOUT p_agendamento_id INT DEFAULT NULL)
LANGUAGE plpgsql AS $$
DECLARE v_medico INT;
BEGIN
    SELECT medico_id INTO v_medico FROM horarios_disponiveis WHERE id = p_horario_id;
    IF v_medico IS NULL THEN
        RAISE EXCEPTION 'Horário % não existe.', p_horario_id;
    END IF;
    INSERT INTO agendamentos (paciente_id, medico_id, horario_id)
    VALUES (p_paciente_id, v_medico, p_horario_id)
    RETURNING id INTO p_agendamento_id;
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'Esse horário já está reservado.';
END;
$$;

-- PROCEDURE 2: remarcar consulta (troca o horário mantendo o status 'agendada';
-- o horário antigo fica livre e o novo passa a ser protegido pelo índice único parcial)
CREATE OR REPLACE PROCEDURE sp_remarcar_consulta(p_agendamento_id INT, p_novo_horario_id INT)
LANGUAGE plpgsql AS $$
DECLARE
    v_status      VARCHAR(20);
    v_medico      INT;
    v_novo_medico INT;
BEGIN
    SELECT status, medico_id INTO v_status, v_medico
      FROM agendamentos WHERE id = p_agendamento_id FOR UPDATE;
    IF v_status IS NULL THEN
        RAISE EXCEPTION 'Agendamento % não existe.', p_agendamento_id;
    END IF;
    IF v_status <> 'agendada' THEN
        RAISE EXCEPTION 'Só é possível remarcar consultas ativas.';
    END IF;
    SELECT medico_id INTO v_novo_medico FROM horarios_disponiveis WHERE id = p_novo_horario_id;
    IF v_novo_medico IS DISTINCT FROM v_medico THEN
        RAISE EXCEPTION 'O novo horário deve ser do mesmo médico.';
    END IF;
    UPDATE agendamentos SET horario_id = p_novo_horario_id WHERE id = p_agendamento_id;
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'O novo horário já está reservado.';
END;
$$;

-- PROCEDURE 3: cancelar consulta (somente se estiver ativa)
CREATE OR REPLACE PROCEDURE sp_cancelar_consulta(p_agendamento_id INT)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE agendamentos SET status = 'cancelada'
     WHERE id = p_agendamento_id AND status = 'agendada';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Consulta inexistente ou já finalizada.';
    END IF;
END;
$$;
