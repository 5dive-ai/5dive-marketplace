The two public Russian Trusted CA certificates (root + 2024 sub CA) are not shipped in this pack
(the 5dive export tripwire refuses any .pem). gwar.py needs them only for gwar.mil.ru.
Download them once into this folder from the official distribution points:
  https://nuc-cdp.digital.gov.ru/cdp/rootca_ssl_rsa2022.crt  -> russian_trusted_root_ca.pem
  https://nuc-cdp.digital.gov.ru/cdp/subca_ssl_rsa2024.crt   -> russian_trusted_sub_ca.pem
(convert with: openssl x509 -inform DER -in <file>.crt -out <name>.pem). Never disable TLS checks.
