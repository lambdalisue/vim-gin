" Completes from the candidates the prompt of an action was given.
function! gin#input#complete(arglead, cmdline, cursorpos) abort
  return filter(copy(get(b:, 'gin_input_candidates', [])), { _, v -> stridx(v, a:arglead) == 0 })
endfunction
