# AFRONT Workspace

Primeira versão funcional do protótipo AFRONT: login por convite, acesso por perfil, portal do cliente e biblioteca de ficheiros/links com armazenamento privado no Supabase.

## 1. Preparar o Supabase

1. No projeto `gqxulvsvnklocxvyxafh`, abre **SQL Editor** e executa todo o conteúdo de `schema.sql`.
2. Em **Authentication → Sign In / Providers**, mantém o registo público desativado. Os utilizadores devem ser criados por convite pela direção.
3. Cria o primeiro utilizador executivo em **Authentication → Users → Add user**.
4. Copia o UID desse utilizador e cria o perfil no SQL Editor, substituindo os dados do exemplo no final de `schema.sql`.
5. Cria as marcas na tabela `brands`. Para profissionais, liga o perfil à marca em `brand_members`. Para clientes, define `role='client'` e o `client_brand_id` correspondente. Também adiciona o cliente a `brand_members` para autorizar o envio de materiais.
6. Para criar mais utilizadores, adiciona-os em Authentication e depois cria o perfil e as associações. O cliente deve receber uma palavra-passe temporária e alterá-la após o primeiro acesso.

Exemplo de associação de acesso:

```sql
insert into public.brand_members(brand_id,user_id,can_upload)
values ('UUID_DA_MARCA','UUID_DO_UTILIZADOR',true);
```

Não uses a chave `service_role` no browser. As tabelas e o bucket privado aplicam RLS; o código cliente usa apenas a chave pública anon/publishable.

## 2. Configurar a aplicação

1. Copia `config.example.js` para `config.js`.
2. Preenche a chave pública anon/publishable em `anonKey`. O URL do projeto já está preenchido.
3. Abre `index.html` num servidor estático local ou publica os ficheiros num hosting estático. `config.js` está ignorado pelo Git.
4. Em Authentication → URL Configuration, adiciona o domínio publicado e o endereço de redirecionamento para recuperação de palavra-passe.

## Acessos

- **CEO / Co-founder:** visão de todas as marcas, biblioteca, perfis e alteração do estado dos materiais.
- **Profissional:** apenas marcas atribuídas em `brand_members`.
- **Cliente:** portal da marca associada em `client_brand_id`; pode guardar ficheiros e links, e consultar os materiais partilhados.

O cliente não consegue alterar o próprio perfil ou aprovar materiais. A associação de perfis e marcas é feita pela direção no Supabase.

## Limites desta primeira versão

- Upload máximo de 50 MB por ficheiro.
- O protótipo de calendário, tarefas, reuniões e relatórios ainda não foi ligado a tabelas reais.
- Os utilizadores e as permissões são configurados no Supabase; este MVP não inclui um formulário público de registo nem um ecrã de convite.
