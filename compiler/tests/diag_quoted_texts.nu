// diag_quoted_texts.nu — each declaration reports its own quote, and a
// quoted character is its number (AGORA-1380).

@ one → s { ^ "text" }

@ two → u { ^ 'a' }

@ three → s { ^ 'text' }

@ main → i { ^ 0 }
