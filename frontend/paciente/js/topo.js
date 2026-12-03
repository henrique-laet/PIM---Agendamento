// VitaCare - Topo das páginas internas do paciente (guarda, saudação, tema, sair)
import { sessao } from '../../shared/js/api.js';
import { alternarTema } from '../../shared/js/ui.js';
import { exigirLogin, sair } from '../../shared/js/guarda.js';

export function iniciarPagina(ativa) {
  const usuario = exigirLogin('paciente');
  if (!usuario) return null;
  document.getElementById('btn-tema').addEventListener('click', alternarTema);
  document.getElementById('btn-sair').addEventListener('click', sair);
  document.getElementById('saudacao').textContent = `Olá, ${(usuario.nome ?? '').split(' ')[0]}`;
  document.querySelector(`[data-nav="${ativa}"]`)?.setAttribute('aria-current', 'page');
  return usuario;
}

// Sessão vencida no servidor (401): limpa e volta para o login.
export function sessaoVenceu(erro) {
  if (erro?.status !== 401) return false;
  sessao.limpar();
  location.replace('entrar.html');
  return true;
}
