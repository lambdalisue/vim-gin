" Read the vim-gin buffer {bufnr}, the current one by default, again.
function! gin#util#reload(...) abort
  let l:bufnr = a:0 ? a:1 : bufnr()
  call luaeval('require("gin.host.entry").read_buffer(_A[1], _A[2])', [l:bufnr, bufname(l:bufnr)])
endfunction

" expand({expr}), a vim-gin buffer showing one file standing for that file.
function! gin#util#expand(expr) abort
  return luaeval('require("gin.host.entry").shown_file(_A)', expand(a:expr))
endfunction

" The root of the worktree holding {path}, or of the current buffer or
" directory; '' outside any.
function! gin#util#worktree(...) abort
  return luaeval('require("gin.host.entry").root(_A)', a:0 ? a:1 : '')
endfunction
