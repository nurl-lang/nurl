### Security

- **A closure can give a captured string binding a new value**
  (AGORA-1511). `` : ~ s a `x`  : r \ → v { = a `y` }  ( r ) `` ended in
  "free(): invalid pointer": the closure stored the literal's address, and
  the binding freed it. The closure now copies the value in and releases
  the old text, as an assignment outside a closure does.
