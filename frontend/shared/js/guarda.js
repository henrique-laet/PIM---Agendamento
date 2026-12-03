// VitaCare - Proteção de páginas e encerramento de sessão
// ATENÇÃO: isto é conforto de navegação, não segurança. Quem protege os dados
// de verdade é a API ([Authorize] + perfil no token JWT).
import { sessao } from './api.js';

// Caminhos calculados a partir deste arquivo (frontend/shared/js/guarda.js),
// então funcionam de qualquer página, em qualquer pasta.
const ENTRADA = {
  paciente: new URL('../../paciente/entrar.html', import.meta.url).href,
  admin: new URL('../../admin/entrar.html', import.meta.url).href,
};

/**
 * Chame no topo de cada página protegida: const usuario = exigirLogin('paciente');
 * Sem sessão válida ou com perfil diferente do exigido, redireciona para o login
 * e devolve null. Com sessão válida, devolve os dados da sessão.
 */
export function exigirLogin(perfil) {
  const expirou = sessao.expirada();
  if (expirou || sessao.perfil !== perfil) {
    if (expirou) sessao.limpar();
    location.replace(ENTRADA[perfil] ?? ENTRADA.paciente);
    return null;
  }
  return sessao.obter();
}

/** Encerra a sessão e volta para a tela de login do perfil que estava logado. */
export function sair() {
  const perfil = sessao.perfil;
  sessao.limpar();
  location.replace(ENTRADA[perfil] ?? ENTRADA.paciente);
}
