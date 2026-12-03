using Dapper;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using VitaCare.Api.Data;

namespace VitaCare.Api.Controllers;

public class NovoMedicoRequest
{
    public string Nome { get; set; } = "";
    public string Crm { get; set; } = "";
    public int EspecialidadeId { get; set; }
    public string? Bio { get; set; }
}

public class AtivoRequest
{
    public bool Ativo { get; set; }
}

// Painel administrativo: tudo aqui exige token com perfil "admin".
[ApiController]
[Route("api/admin")]
[Authorize(Roles = "admin")]
public class AdminController : ControllerBase
{
    private readonly DbConnectionFactory _db;

    public AdminController(DbConnectionFactory db)
    {
        _db = db;
    }

    // GET /api/admin/resumo
    [HttpGet("resumo")]
    public async Task<IActionResult> Resumo()
    {
        using var c = _db.Criar();
        var totais = await c.QuerySingleAsync(@"
            SELECT (SELECT count(*) FROM pacientes) AS ""pacientes"",
                   (SELECT count(*) FROM medicos WHERE ativo) AS ""medicos"",
                   (SELECT count(*) FROM agendamentos WHERE status = 'agendada') AS ""agendadas"",
                   (SELECT count(*) FROM agendamentos WHERE status = 'cancelada') AS ""canceladas"",
                   (SELECT count(*) FROM horarios_disponiveis WHERE disponivel AND data_hora > NOW()) AS ""horariosLivres""");
        var porEspecialidade = (await c.QueryAsync(@"
            SELECT e.nome AS ""nome"", count(a.id) AS ""total""
            FROM especialidades e
            LEFT JOIN medicos m ON m.especialidade_id = e.id
            LEFT JOIN agendamentos a ON a.medico_id = m.id AND a.status = 'agendada'
            GROUP BY e.nome ORDER BY e.nome")).ToList();
        return Ok(new { totais, porEspecialidade });
    }

    // GET /api/admin/pacientes
    [HttpGet("pacientes")]
    public async Task<IActionResult> Pacientes()
    {
        using var c = _db.Criar();
        return Ok((await c.QueryAsync(@"
            SELECT p.id AS ""id"", u.id AS ""usuarioId"", u.nome AS ""nome"", u.email AS ""email"",
                   p.cpf AS ""cpf"", p.telefone AS ""telefone"", p.data_nascimento AS ""dataNascimento"",
                   u.criado_em AS ""criadoEm"", u.ativo AS ""ativo"",
                   (SELECT count(*) FROM agendamentos a WHERE a.paciente_id = p.id) AS ""consultas""
            FROM pacientes p JOIN usuarios u ON u.id = p.usuario_id
            ORDER BY u.criado_em DESC")).ToList());
    }

    // GET /api/admin/agendamentos
    [HttpGet("agendamentos")]
    public async Task<IActionResult> Agendamentos()
    {
        using var c = _db.Criar();
        return Ok((await c.QueryAsync(@"
            SELECT a.id AS ""id"", a.status AS ""status"", h.data_hora AS ""dataHora"", a.criado_em AS ""criadoEm"",
                   p.id AS ""pacienteId"", u.nome AS ""pacienteNome"", m.nome AS ""medicoNome"", e.nome AS ""especialidade""
            FROM agendamentos a
            JOIN pacientes p ON p.id = a.paciente_id
            JOIN usuarios u ON u.id = p.usuario_id
            JOIN medicos m ON m.id = a.medico_id
            JOIN especialidades e ON e.id = m.especialidade_id
            JOIN horarios_disponiveis h ON h.id = a.horario_id
            ORDER BY h.data_hora DESC")).ToList());
    }

    // GET /api/admin/medicos (inclui inativos)
    [HttpGet("medicos")]
    public async Task<IActionResult> Medicos()
    {
        using var c = _db.Criar();
        return Ok((await c.QueryAsync(@"
            SELECT m.id AS ""id"", m.nome AS ""nome"", m.crm AS ""crm"", m.especialidade_id AS ""especialidadeId"",
                   e.nome AS ""especialidade"", m.bio AS ""bio"", m.ativo AS ""ativo"",
                   (SELECT count(*) FROM horarios_disponiveis h
                     WHERE h.medico_id = m.id AND h.disponivel AND h.data_hora > NOW()) AS ""horariosLivres"",
                   (SELECT count(*) FROM agendamentos a
                     WHERE a.medico_id = m.id AND a.status = 'agendada') AS ""agendadas""
            FROM medicos m JOIN especialidades e ON e.id = m.especialidade_id
            ORDER BY m.nome")).ToList());
    }

    // POST /api/admin/medicos -> cadastra o médico e já gera 14 dias de horários
    [HttpPost("medicos")]
    public async Task<IActionResult> CriarMedico(NovoMedicoRequest req)
    {
        var nome = (req.Nome ?? "").Trim();
        var crm = (req.Crm ?? "").Trim().ToUpperInvariant();
        var bio = string.IsNullOrWhiteSpace(req.Bio) ? null : req.Bio.Trim();
        if (nome.Length < 3 || nome.Length > 120)
            return BadRequest(new { erro = "Informe o nome do médico (3 a 120 caracteres)." });
        if (crm.Length < 4 || crm.Length > 20)
            return BadRequest(new { erro = "Informe um CRM válido, como CRM-SP 123456." });

        using var c = _db.Criar();
        c.Open();

        var especialidadeExiste = await c.ExecuteScalarAsync<bool>(
            "SELECT EXISTS (SELECT 1 FROM especialidades WHERE id = @id)", new { id = req.EspecialidadeId });
        if (!especialidadeExiste)
            return BadRequest(new { erro = "Escolha uma especialidade." });

        var crmExiste = await c.ExecuteScalarAsync<bool>(
            "SELECT EXISTS (SELECT 1 FROM medicos WHERE crm = @crm)", new { crm });
        if (crmExiste)
            return Conflict(new { erro = "Já existe um médico com este CRM." });

        using var transacao = c.BeginTransaction();
        var id = await c.ExecuteScalarAsync<int>(
            @"INSERT INTO medicos (nome, crm, especialidade_id, bio)
              VALUES (@nome, @crm, @esp, @bio) RETURNING id",
            new { nome, crm, esp = req.EspecialidadeId, bio }, transacao);

        await c.ExecuteAsync(
            @"INSERT INTO horarios_disponiveis (medico_id, data_hora)
              SELECT @id, (CURRENT_DATE + d.dia) + h.hora
              FROM generate_series(1, 14) AS d(dia)
              CROSS JOIN (VALUES ('09:00'::time), ('10:00'), ('11:00'),
                                 ('14:00'), ('15:00'), ('16:00')) AS h(hora)
              WHERE EXTRACT(ISODOW FROM CURRENT_DATE + d.dia) < 6",
            new { id }, transacao);

        transacao.Commit();
        return StatusCode(201, new { id });
    }

    // PUT /api/admin/medicos/3/ativo  { "ativo": false }
    [HttpPut("medicos/{id:int}/ativo")]
    public async Task<IActionResult> AtivarMedico(int id, AtivoRequest req)
    {
        using var c = _db.Criar();
        var linhas = await c.ExecuteAsync("UPDATE medicos SET ativo = @ativo WHERE id = @id", new { id, ativo = req.Ativo });
        return linhas == 0 ? NotFound(new { erro = "Médico não encontrado." }) : NoContent();
    }

    // PUT /api/admin/pacientes/7/ativo  (id do USUÁRIO) - desativado não consegue entrar
    [HttpPut("pacientes/{usuarioId:int}/ativo")]
    public async Task<IActionResult> AtivarPaciente(int usuarioId, AtivoRequest req)
    {
        using var c = _db.Criar();
        var linhas = await c.ExecuteAsync(
            "UPDATE usuarios SET ativo = @ativo WHERE id = @usuarioId AND perfil = 'paciente'",
            new { usuarioId, ativo = req.Ativo });
        return linhas == 0 ? NotFound(new { erro = "Paciente não encontrado." }) : NoContent();
    }

    // DELETE /api/admin/agendamentos/5 -> cancela e devolve o horário à agenda
    [HttpDelete("agendamentos/{id:int}")]
    public async Task<IActionResult> Cancelar(int id)
    {
        using var c = _db.Criar();
        c.Open();
        using var transacao = c.BeginTransaction();
        var horarioId = await c.ExecuteScalarAsync<int?>(
            "UPDATE agendamentos SET status = 'cancelada' WHERE id = @id AND status = 'agendada' RETURNING horario_id",
            new { id }, transacao);
        if (horarioId is null)
            return NotFound(new { erro = "Agendamento não encontrado ou já finalizado." });

        await c.ExecuteAsync(
            "UPDATE horarios_disponiveis SET disponivel = TRUE WHERE id = @horarioId",
            new { horarioId }, transacao);
        transacao.Commit();
        return NoContent();
    }

    // PUT /api/admin/agendamentos/5/concluir
    [HttpPut("agendamentos/{id:int}/concluir")]
    public async Task<IActionResult> Concluir(int id)
    {
        using var c = _db.Criar();
        var linhas = await c.ExecuteAsync(
            "UPDATE agendamentos SET status = 'concluida' WHERE id = @id AND status = 'agendada'", new { id });
        return linhas == 0 ? NotFound(new { erro = "Agendamento não encontrado ou já finalizado." }) : NoContent();
    }
}
