// VitaCare - Validações e máscaras de formulário (funções puras, sem DOM)

export const somenteDigitos = (valor) => String(valor ?? '').replace(/\D/g, '');

/* ===== Máscaras: recebem o que foi digitado e devolvem o texto formatado ===== */

// 12345678901 -> 123.456.789-01
export function mascararCpf(valor) {
  const d = somenteDigitos(valor).slice(0, 11);
  const grupos = [d.slice(0, 3), d.slice(3, 6), d.slice(6, 9)].filter(Boolean).join('.');
  return d.length > 9 ? `${grupos}-${d.slice(9)}` : grupos;
}

// 11987654321 -> (11) 98765-4321   |   1134567890 -> (11) 3456-7890
export function mascararTelefone(valor) {
  const d = somenteDigitos(valor).slice(0, 11);
  if (d.length === 0) return '';
  if (d.length <= 2) return `(${d}`;
  if (d.length <= 6) return `(${d.slice(0, 2)}) ${d.slice(2)}`;
  const corte = d.length > 10 ? 7 : 6; // celular: 5+4 dígitos; fixo: 4+4
  return `(${d.slice(0, 2)}) ${d.slice(2, corte)}-${d.slice(corte)}`;
}

/* ===== Validadores: devolvem true/false ===== */

// Confere os dois dígitos verificadores, não só o tamanho.
export function validarCpf(valor) {
  const d = somenteDigitos(valor);
  if (d.length !== 11 || /^(\d)\1{10}$/.test(d)) return false; // 111.111.111-11 etc.
  const digito = (qtd) => {
    let soma = 0;
    for (let i = 0; i < qtd; i++) soma += Number(d[i]) * (qtd + 1 - i);
    const resto = (soma * 10) % 11;
    return resto === 10 ? 0 : resto;
  };
  return digito(9) === Number(d[9]) && digito(10) === Number(d[10]);
}

export const emailValido = (valor) => /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(String(valor).trim());

// DDD + número (10 ou 11 dígitos). Celular (11 dígitos) começa com 9.
export function telefoneValido(valor) {
  const d = somenteDigitos(valor);
  if (d.length !== 10 && d.length !== 11) return false;
  if (Number(d.slice(0, 2)) < 11) return false;
  return d.length === 10 || d[2] === '9';
}

/* ===== Força da senha (só informativa: quem manda é o mínimo de 8 caracteres) ===== */
export function avaliarSenha(senha) {
  if (!senha) return { nivel: 0, rotulo: '' };
  if (senha.length < 8) return { nivel: 1, rotulo: 'fraca' };
  const variedade = [
    /[a-z]/.test(senha) && /[A-Z]/.test(senha),
    /\d/.test(senha),
    /[^A-Za-z0-9]/.test(senha),
  ].filter(Boolean).length;
  const pontos = variedade + (senha.length >= 12 ? 1 : 0);
  if (pontos <= 1) return { nivel: 1, rotulo: 'fraca' };
  if (pontos === 2) return { nivel: 2, rotulo: 'média' };
  return { nivel: 3, rotulo: 'forte' };
}
