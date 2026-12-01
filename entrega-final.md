---
type: reference
title: "Documentação Final do Projeto — Borbolêlalá Moda Infantil (PDV e Gestão de Estoque)"
description: "Entrega referente à Unidade 4 – Entrega e Documentação do Projeto (Faculdade Unyleya)"
status: active
owner: human:christian-sperb
resource: https://d2y30bnb7dce2o.cloudfront.net/
tags:
  - unyleya
  - entrega-final
  - pdv
  - estoque
  - react
  - nodejs
  - mongodb
  - aws
generated:
  by: marina-pm/crew-v1
  at: 2026-12-01T00:00:00Z
sources:
  - id: repo
    resource: https://github.com/chrissperb/3P-1-frontend
    title: Repositório oficial 3P-1-frontend (Borbolêlalá PDV)
  - id: modelo-u4
    resource: /entrega-final/modelo_documentacao_unidade4.pdf
    title: Modelo de Documentação Final do Projeto — Unidade 4
---

# MODELO DE DOCUMENTAÇÃO FINAL DO PROJETO
**Entrega referente à Unidade 4 – Entrega e Documentação do Projeto**

---

## 1. IDENTIFICAÇÃO DO PROJETO

- **Nome do Projeto:** Borbolêlalá Moda Infantil — Sistema de Frente de Caixa (PDV), Gestão de Estoque e Relatórios Gerenciais
- **Aluno:** Christian Sperb
- **Curso:** Análise e Desenvolvimento de Sistemas
- **Disciplina:** Projetos e Práticas de Extensão IV
- **Professora:** Maria Eduarda de Araújo Cardoso
- **Data de Entrega:** 01/12/2026
- **Versão do Documento:** 1.0.0

---

## 2. RESUMO DO PROJETO

O sistema **Borbolêlalá Moda Infantil** é uma aplicação web Fullstack desenvolvida para modernizar e centralizar a operação comercial de uma loja de vestuário infantil, integrando Frente de Caixa (PDV), controle de estoque (Backoffice), cotação logística de fretes e painel analítico de vendas em uma única plataforma acessível por navegadores desktop e dispositivos móveis.

### Problema que o projeto busca resolver

Pequenos e médios varejistas de moda frequentemente operam com controles manuais ou planilhas desconectadas entre o balcão de vendas e o estoque físico. Essa fragmentação ocasiona divergências de saldo (venda de peças já esgotadas), lentidão no atendimento ao cliente durante o cálculo de envio pelos Correios/transportadoras, ausência de rastreabilidade sobre cancelamentos e falta de visibilidade financeira em tempo real sobre faturamento líquido, ticket médio e giro de mercadorias.

### Principais benefícios da solução

- **Sincronização imediata entre vendas e estoque:** cada checkout concluído no PDV deduz automaticamente as unidades vendidas no banco de dados MongoDB, enquanto a exclusão administrativa de um pedido estorna os itens de volta ao saldo disponível.
- **Agilidade no atendimento e cálculo logístico:** integração direta via proxy seguro com a API **SuperFrete** e consulta de endereço por CEP (ViaCEP), permitindo cotar fretes (PAC, Sedex e Mini Envios) na própria tela do PDV sem expor credenciais no navegador.
- **Tomada de decisão orientada a dados:** dashboard gerencial com gráficos interativos (Recharts), filtros temporais flexíveis, busca instantânea em tempo real e indicadores de saúde do estoque (alerta de estoque crítico, produtos mais e menos vendidos, valor investido a preço de custo e faturamento líquido).
- **Segurança e alta disponibilidade em nuvem:** controle de acesso autenticado via JWT com perfis de permissão (`admin` e `vendedor`), infraestrutura publicada na **AWS** (CloudFront HTTPS + S3 + EC2 + SSM) com pipeline CI/CD automatizado no GitHub Actions, pré-flight de validação antes da virada de versão e coexistência com ambiente secundário (GitHub Pages + Render).

---

## 3. OBJETIVOS DO SISTEMA

### Objetivo Geral

Desenvolver, testar, proteger e implantar em ambiente de nuvem uma aplicação web Fullstack desacoplada (SPA React no Front-end e API REST Node.js/Express + MongoDB no Back-end) capaz de gerenciar de ponta a ponta o fluxo de vendas em Frente de Caixa (PDV), o inventário de produtos, a cotação de fretes e a análise gerencial de resultados da loja Borbolêlalá Moda Infantil.

### Objetivos Específicos

- **Autenticação e Controle de Acesso (RBAC):** implementar login seguro com senhas criptografadas (`bcrypt`), sessão stateless via token JWT (`Bearer`) e restrição de rotas administrativas por middleware (`verificarToken` e `apenasAdmin`).
- **Gestão Completa de Estoque (CRUD):** disponibilizar interface responsiva para cadastro, listagem, pesquisa instantânea por nome, edição de preços (custo e venda) e quantidades, e exclusão protegida de produtos.
- **Frente de Caixa (PDV) e Carrinho Inteligente:** oferecer catálogo filtrável dinamicamente por categorias, agrupamento automático de itens no carrinho, trava contra adição acima do saldo em estoque e checkout com baixa automática no banco de dados.
- **Integração Logística com API Externa:** construir camada de serviço proxy no backend para consumo da API SuperFrete (cálculo de frete por CEP, peso e dimensões) e consulta de CEP via ViaCEP.
- **Painel de Relatórios e Dashboard Analítico:** apresentar indicadores financeiros (Valor em Estoque, Faturamento Líquido, Vendas Válidas, Ticket Médio), gráficos de tendência e distribuição por status, ranking de produtos e gestão do ciclo de vida dos pedidos (atualização de status e cancelamento com estorno de estoque).
- **Qualidade, Segurança e Automação de Deploy (DevSecOps):** garantir cobertura por testes automatizados (Jest no backend, Vitest no frontend e smoke tests de produção), proteção de borda HTTPS e entrega contínua via GitHub Actions com federação OIDC para a AWS.

---

## 4. TECNOLOGIAS UTILIZADAS

As tecnologias, linguagens, frameworks e ferramentas abaixo refletem os manifestos reais do repositório (`package.json` na raiz e `frontend/package.json`) e a infraestrutura operacional implantada.

### Front-end

- **HTML5 e CSS3:** estruturação semântica e estilização centralizada em `frontend/src/index.css`, adotando linguagem visual **Glassmorphism**, CSS Custom Properties (variáveis de tema), CSS Grid, Flexbox e design responsivo *Mobile-First*.
- **JavaScript (ES6+ / ES Modules):** lógica reativa no cliente e consumo assíncrono da API REST via `fetch`.
- **React (`^19.2.4`) e React DOM (`^19.2.4`):** biblioteca principal para construção da Single Page Application (SPA) baseada em componentes e hooks (`useState`, `useEffect`, `useMemo`).
- **React Router DOM (`^7.14.0`):** roteamento client-side entre as visões de Login, PDV, Estoque e Relatórios.
- **Vite (`^8.0.1`) e `@vitejs/plugin-react` (`^6.0.1`):** servidor de desenvolvimento rápido com HMR e empacotador otimizado para produção.
- **Recharts (`^2.15.0`):** biblioteca de visualização de dados em SVG utilizada nos gráficos de evolução de faturamento e distribuição de pedidos do dashboard.

### Back-end

- **Node.js (`20.x` LTS):** ambiente de execução JavaScript server-side (CommonJS).
- **Express (`^5.2.1`):** framework web minimalista para roteamento HTTP, encadeamento de middlewares e exposição da API RESTful JSON.
- **Mongoose (`^9.2.4`):** Object Data Modeling (ODM) para modelagem de schemas, validações e comunicação com o MongoDB.
- **JSON Web Token — `jsonwebtoken` (`^9.0.3`):** emissão e verificação de tokens JWT assinados com algoritmo `HS256`.
- **Bcrypt (`^6.0.0`):** geração de hash criptográfico irreversível de senhas com *salt rounds* (custo 10).
- **Axios (`^1.13.6`):** cliente HTTP baseado em Promises utilizado pelo `FreteService` para integração server-to-server com a API SuperFrete.
- **CORS (`^2.8.6`) e Dotenv (`^17.3.1`):** controle de compartilhamento de recursos entre origens e carregamento de variáveis de ambiente.
- **Swagger (`swagger-jsdoc ^6.2.8` e `swagger-ui-express ^5.0.1`):** documentação interativa OpenAPI 3.0 montada em `/api-docs` apenas em ambientes não produtivos (`NODE_ENV !== 'production'`).
- **Nodemon (`^3.1.14`):** recarregamento automático do servidor durante o desenvolvimento local.

### Banco de Dados

- **MongoDB (`8.0`):** banco de dados NoSQL orientado a documentos.
- **MongoDB Atlas (Cluster `M0` Free Tier — região `sa-east-1` / São Paulo):** serviço gerenciado em nuvem hospedando o banco lógico `borbolelala-estoque` com replica set de 3 nós, conexão criptografada via TLS (`mongodb+srv://`) e usuário de aplicação dedicado com privilégio mínimo (`readWrite`).

### Cloud e Infraestrutura

- **Amazon Web Services (AWS — região `us-east-2` / Ohio) — Ambiente Principal:**
  - **Amazon CloudFront:** rede global de distribuição de conteúdo (CDN) com terminação HTTPS/TLS 1.2+, servindo a SPA estática e roteando `/api/*` para a origem de backend.
  - **Amazon S3:** armazenamento privado do build estático do frontend (acessado via Origin Access Control — OAC) e bucket de artefatos/releases versionados e backups.
  - **Amazon EC2 (`t4g.micro` ARM64 — Amazon Linux 2023):** instância de computação com Elastic IP fixo executando **Nginx** (proxy reverso e filtro de borda na porta 80) e o serviço Node.js gerenciado por **`systemd`** (`borbolelala-api.service` em loopback `:3000`).
  - **AWS Systems Manager (SSM):** *Parameter Store* (`SecureString` com KMS) para guarda de segredos de produção e *Run Command* / *Session Manager* para deploy e operação remota sem necessidade de porta SSH (22) aberta.
  - **AWS IAM OIDC:** federação de identidade OpenID Connect permitindo que o GitHub Actions assuma a role de deploy sem chaves estáticas.
  - **AWS Budgets + SSM Automation:** monitoramento financeiro com alertas em US$ 20 e US$ 60 e ação automática de contenção (*kill switch* `STOP_EC2_INSTANCES`) em US$ 80.
- **GitHub Pages e Render — Ambiente Secundário:** hospedagem estática adicional da SPA no GitHub Pages e Web Service Node.js no Render, compartilhando o banco Atlas M0.

### Versionamento e CI/CD

- **Git e GitHub:** controle de versão distribuído, gestão de branches, Pull Requests e guarda de variáveis/secrets de pipeline.
- **GitHub Actions:** automação de integração e entrega contínua (`.github/workflows/pipeline.yml` e `.github/workflows/ci.yml`).

### Testes e Qualidade de Código

- **Jest (`^30.4.2`) e Supertest (`^7.2.2`):** suíte de testes unitários e de integração HTTP das rotas, controllers, services e middlewares do backend.
- **Vitest (`^4.1.9`), React Testing Library (`@testing-library/react ^16.3.2`, `jest-dom ^6.9.1`, `user-event ^14.6.1`) e JSDOM (`^29.1.1`):** suíte de testes de componentes, fluxos de tela e cobertura (`@vitest/coverage-v8`) do frontend.
- **ESLint (`^9.39.4`):** análise estática de código JavaScript/JSX com plugins para React Hooks e React Refresh.

---

## 5. ARQUITETURA DO SISTEMA

### Organização e Padrões Arquiteturais

O sistema adota uma arquitetura **Cliente-Servidor Desacoplada** combinada ao padrão **MVC estendido com Camada de Serviços (`Routes → Controllers → Services → Models`)** no Back-end e uma **Single Page Application (SPA)** componentizada no Front-end:

1. **Camada de Apresentação (`frontend/` — SPA React):** executada no navegador do usuário, gerencia estado de interface, roteamento client-side, carrinho de compras e renderização de gráficos. Comunica-se com o servidor exclusivamente via requisições HTTP assíncronas transportando JSON e cabeçalho `Authorization: Bearer <token>`.
2. **Camada de Roteamento e Middlewares (`routes/` e `middlewares/`):** intercepta as requisições recebidas pelo Express, aplica validação de token JWT (`verificarToken`), autorização por perfil (`apenasAdmin`) e tratamento centralizado de exceções (`errorHandler.js`).
3. **Camada de Controle (`controllers/`):** adapta o protocolo HTTP — extrai parâmetros (`req.params`, `req.body`), aciona o serviço correspondente e formata o código de status HTTP (`200`, `201`, `400`, `401`, `403`, `404`, `500`) e o payload JSON.
4. **Camada de Negócio / Serviços (`services/`):** concentra as regras de domínio (cálculo de checkout, verificação de disponibilidade e baixa de estoque, hash de senhas, estorno de itens e proxy HTTP para a API externa SuperFrete), mantendo os controllers enxutos.
5. **Camada de Persistência (`models/`):** define os schemas Mongoose (`Usuario`, `Produto` e `Pedido`), tipos de dados, índices de unicidade e validações estruturais aplicadas sobre o MongoDB Atlas.

### Estrutura de Diretórios do Projeto

```text
3P-1-frontend/
├── server.js                      # Ponto de entrada da API Express e conexão MongoDB
├── package.json                   # Dependências e scripts do Back-end
├── routes/                        # Definição de endpoints REST e proteção por middlewares
│   ├── usuarioRoutes.js           # /api/login e /api/usuarios
│   ├── produtoRoutes.js           # /api/produtos e /api/produtos/:id
│   ├── pedidoRoutes.js            # /api/pedidos, /:id/status e /:id
│   └── freteRoutes.js             # /api/frete, /etiqueta e /imprimir
├── controllers/                   # Controladores HTTP (Usuario, Produto, Pedido, Frete)
├── services/                      # Regras de negócio e integração externa (SuperFrete)
├── models/                        # Modelos Mongoose (MongoDB)
│   ├── usuario/Usuario.js
│   ├── produto/Produto.js
│   └── pedido/Pedido.js
├── middlewares/                   # authMiddleware.js (JWT/RBAC) e errorHandler.js
├── __tests__/                     # 12 suítes / 80 testes automatizados do Back-end (Jest)
├── deploy/                        # Configurações de produção AWS (Nginx, systemd, user-data, bin)
├── scripts/                       # Scripts de deploy, rollback, smoke test e provisionamento AWS
├── .github/workflows/             # Pipelines CI/CD (pipeline.yml e ci.yml)
└── frontend/                      # Aplicação SPA React + Vite
    ├── package.json               # Dependências e scripts do Front-end
    └── src/
        ├── main.jsx               # Inicialização da árvore React
        ├── App.jsx                # Layout global, cabeçalho, navegação e sessão
        ├── index.css              # Design System global (Glassmorphism e responsividade)
        ├── components/            # Componentes reutilizáveis (CardResumo, FormProduto, ModalConfirmacao)
        ├── pages/                 # Telas principais (Login, Pdv, Estoque, Relatorios)
        └── __tests__/             # 6 suítes / 66 testes automatizados do Front-end (Vitest)
```

### Diagrama de Arquitetura e Topologia em Nuvem

```mermaid
graph LR
    U[Navegador do Usuário] -->|HTTPS / TLS 1.2+| CF[Amazon CloudFront CDN]
    CF -->|Rota padrão /* + OAC| S3[(Amazon S3<br/>Build Estático SPA React)]
    CF -->|Rota /api/* + X-Origin-Verify| SG[Security Group<br/>Prefix List CloudFront]

    subgraph EC2[Amazon EC2 t4g.micro — us-east-2]
        NG[Nginx Reverse Proxy :80]
        API[Node.js 20 + Express :3000<br/>systemd borbolelala-api]
        NG -->|proxy_pass loopback| API
    end

    SG --> NG
    API -->|Mongoose TLS| ATLAS[(MongoDB Atlas M0 — sa-east-1<br/>DB: borbolelala-estoque)]
    API -->|Axios Proxy + Bearer Token| SF((API Externa<br/>SuperFrete))

    GHA[GitHub Actions CI/CD] -->|OIDC AssumeRole| S3
    GHA -->|Upload Release .tgz| S3ART[(Amazon S3<br/>Artifacts / Releases)]
    GHA -->|SSM SendCommand| EC2
    SSM[AWS SSM Parameter Store<br/>SecureString KMS] -->|Renderiza .env 0600| EC2
```

### Diagrama de Sequência — Fluxo de Checkout (MVC + Services)

```mermaid
sequenceDiagram
    actor Operador as Operador (Caixa)
    participant SPA as Frontend React (Pdv.jsx)
    participant Edge as CloudFront + Nginx
    participant Auth as authMiddleware (JWT)
    participant Ctrl as PedidoController
    participant Svc as PedidoService
    participant DB as MongoDB Atlas (Mongoose)

    Operador->>SPA: Seleciona produtos, calcula frete e clica em "Finalizar Venda"
    SPA->>Edge: POST /api/pedidos (JSON + Authorization: Bearer <JWT>)
    Edge->>Auth: Encaminha requisição para Express (:3000)
    Auth->>Auth: Valida assinatura HS256 e expiração do token
    Auth-->>Ctrl: Token válido (req.usuario preenchido)
    Ctrl->>Svc: processarCheckout(cliente, endereco, itens)
    loop Para cada item do carrinho
        Svc->>DB: Produto.findOne({ id: item.produtoId })
        DB-->>Svc: Documento do produto + saldo atual
        Svc->>Svc: Valida quantidade disponível e calcula subtotal
        Svc->>DB: Decrementa produto.quantidade e executa produto.save()
    end
    Svc->>DB: new Pedido({ cliente, endereco, itens, totalFinal, status: 'Pago' }).save()
    DB-->>Svc: Documento do pedido persistido
    Svc-->>Ctrl: Retorna pedido criado
    Ctrl-->>SPA: HTTP 201 Created (JSON)
    SPA-->>Operador: Limpa carrinho, atualiza catálogo e exibe confirmação
```

---

## 6. DESCRIÇÃO DAS FUNCIONALIDADES

### 6.1 Login, Autenticação e Cadastro de Usuários

- **Login (`Login.jsx` / `POST /api/login`):** autentica operadores e administradores por e-mail e senha. O backend valida o hash via `bcrypt` e retorna um token JWT com validade de 8 horas, além do nome e perfil (`role`) do usuário. O frontend armazena a sessão no `localStorage` e redireciona automaticamente para a tela de login caso qualquer chamada à API retorne status `401` ou `403`.
- **Cadastro Restrito de Usuários (`POST /api/usuarios`):** não existe auto-cadastro público. A criação de novos operadores exige um token JWT válido de um usuário com perfil `admin` (middlewares `verificarToken` e `apenasAdmin`), além de estar bloqueada na borda pública do Nginx em produção para evitar superfície de enumeração ou abuso.

### 6.2 Painel Administrativo e Gestão de Estoque (Backoffice)

- **Catálogo e Pesquisa Instantânea (`Estoque.jsx`):** lista todos os produtos cadastrados com visualização adaptativa (tabela completa em telas desktop e cartões empilhados em smartphones) e barra de busca em tempo real por nome.
- **Criação e Edição de Produtos (`FormProduto.jsx` / `POST` e `PUT /api/produtos`):** formulário modal para gerenciamento de código identificador numérico (`id`), nome da peça, categoria, quantidade em estoque, preço de custo (`preco`) e preço de venda (`precoVenda`).
- **Exclusão Segura (`ModalConfirmacao.jsx` / `DELETE /api/produtos/:id`):** remoção de itens restrita ao perfil `admin`, exigindo confirmação explícita em modal customizado para evitar exclusões acidentais.

### 6.3 Frente de Caixa (PDV) e Checkout

- **Filtros Dinâmicos por Categoria (`Pdv.jsx`):** gera automaticamente botões de filtro a partir das categorias existentes no catálogo ativo, destacando visualmente produtos com estoque disponível ou esgotado.
- **Carrinho de Compras Inteligente:** agrupa adições repetidas do mesmo produto incrementando a quantidade, calcula subtotais instantaneamente e bloqueia a adição de unidades acima do saldo disponível em estoque.
- **Finalização de Venda (`POST /api/pedidos`):** registra os dados do comprador (ou `"Consumidor Final"` por padrão), endereço de entrega e lista de itens vendidos. O `PedidoService` confere o saldo de cada produto no banco, efetua a baixa automática das quantidades e grava o histórico do pedido com status inicial `Pago`.

### 6.4 Integração com APIs Externas (SuperFrete e ViaCEP)

- **Consulta Automática de Endereço (ViaCEP):** ao informar o CEP do cliente no PDV, o sistema preenche automaticamente logradouro, bairro, cidade e UF.
- **Cotação Logística via Proxy (`FreteService.js` / `POST /api/frete`):** envia CEP de origem e destino, dimensões da embalagem (altura, largura, comprimento), peso e opção de seguro para o backend, que consulta a API **SuperFrete** utilizando o `SUPER_FRETE_TOKEN` armazenado no servidor. Retorna as modalidades disponíveis (como PAC, Sedex e Mini Envios) com preços e prazos para seleção direta no carrinho.
- **Emissão e Impressão de Etiquetas (`POST /api/frete/etiqueta` e `POST /api/frete/imprimir`):** rotas implementadas no backend e protegidas por autenticação JWT; no ambiente AWS de produção, permanecem intencionalmente bloqueadas na borda Nginx (`HTTP 403`) como salvaguarda financeira contra geração acidental de etiquetas faturáveis.

### 6.5 Painel de Relatórios, Dashboard e Gestão de Pedidos

- **Indicadores Financeiros (KPIs — `Relatorios.jsx` e `CardResumo.jsx`):** exibe cartões de resumo com **Valor em Estoque** (calculado pelo preço de custo), **Faturamento Líquido** (soma das vendas válidas no período, excluindo cancelados), **Vendas Válidas** e **Ticket Médio**.
- **Gráficos Analíticos (Recharts):** gráfico de evolução temporal do faturamento e gráfico de distribuição de pedidos por status (`Pendente`, `Pago`, `Enviado`, `Cancelado`), além de rankings de produtos mais vendidos, menos vendidos e alerta de saúde do estoque (itens com saldo $\le 5$ unidades).
- **Filtros de Período e Busca em Tempo Real:** seletores rápidos (últimos 7 dias, 30 dias, mês atual, todo o período), filtro por intervalo de datas personalizado e barra de pesquisa em tempo real com design Glassmorphism que filtra pedidos instantaneamente por nome do cliente, nome de produto contido na venda ou status.
- **Gestão de Status e Cancelamento com Estorno (`PUT /api/pedidos/:id/status` e `DELETE /api/pedidos/:id`):** permite detalhar os itens de cada pedido em formato *accordion*, atualizar o status operacional e realizar a exclusão/cancelamento administrativo, ocasião em que o `PedidoService` devolve automaticamente ao estoque as quantidades de cada produto do pedido removido.

### 6.6 Resumo dos Endpoints da API REST

| Método | Rota | Proteção no Código | Comportamento / Descrição |
|---|---|---|---|
| `GET` | `/` | Pública | Health check da API (`{"status": "online", "versao": "1.0.0"}`). |
| `POST` | `/api/login` | Pública | Autentica e-mail/senha e emite token JWT (expiração de 8h). |
| `POST` | `/api/usuarios` | `verificarToken` + `apenasAdmin` | Cadastra novo usuário com senha em hash `bcrypt` (bloqueado com `403` na borda AWS). |
| `GET` | `/api/produtos` | `verificarToken` | Lista todos os produtos do estoque. |
| `POST` | `/api/produtos` | `verificarToken` | Cadastra novo produto no catálogo. |
| `GET` | `/api/produtos/:id` | `verificarToken` + `apenasAdmin` | Consulta um produto pelo seu `id` numérico. |
| `PUT` | `/api/produtos/:id` | `verificarToken` + `apenasAdmin` | Atualiza dados, preços ou saldo de um produto. |
| `DELETE` | `/api/produtos/:id` | `verificarToken` + `apenasAdmin` | Remove um produto do catálogo. |
| `POST` | `/api/pedidos` | `verificarToken` | Processa checkout, valida saldo, baixa estoque e cria pedido. |
| `GET` | `/api/pedidos` | `verificarToken` | Lista histórico de pedidos ordenado do mais recente ao mais antigo. |
| `PUT` | `/api/pedidos/:id/status` | `verificarToken` + `apenasAdmin` | Atualiza o status de um pedido (`Pendente`, `Pago`, `Enviado`, `Cancelado`). |
| `DELETE` | `/api/pedidos/:id` | `verificarToken` + `apenasAdmin` | Exclui o pedido e estorna as quantidades dos itens de volta ao estoque. |
| `POST` | `/api/frete` | Pública (rate-limit na borda) | Calcula opções de frete via proxy para a API SuperFrete. |
| `POST` | `/api/frete/etiqueta` | `verificarToken` | Solicita emissão de etiqueta na SuperFrete (`403` na borda AWS). |
| `POST` | `/api/frete/imprimir` | `verificarToken` | Obtém link de impressão de etiqueta (`403` na borda AWS). |
| `GET` | `/api-docs` | Apenas em `NODE_ENV !== 'production'` | Documentação Swagger UI (desativada em produção por segurança). |

---

## 7. MODELAGEM DO BANCO DE DADOS

### Estruturação do Banco de Dados

O banco de dados **`borbolelala-estoque`** utiliza o modelo NoSQL orientado a documentos do **MongoDB 8.0**, mapeado na aplicação através de schemas do **Mongoose 9.2**. Os dados são organizados em três coleções principais (`usuarios`, `produtos` e `pedidos`), utilizando subdocumentos embutidos (`itens` e `endereco` dentro de `pedidos`) para preservar o *snapshot* histórico exato de cada venda (preço unitário e nome do produto no momento da compra), mesmo que o produto sofra reajustes de preço ou alterações cadastrais posteriores.

### Modelo Entidade-Relacionamento (MER)

```mermaid
erDiagram
    USUARIO {
        ObjectId _id PK
        string nome "required"
        string email UK "required, unique, lowercase"
        string senha "required, select: false (bcrypt hash)"
        string role "enum: admin | vendedor, default: vendedor"
        date createdAt "timestamps"
        date updatedAt "timestamps"
    }

    PRODUTO {
        ObjectId _id PK
        number id UK "required, unique (ID de negócio)"
        string nome "required"
        string categoria "required"
        number quantidade "required, default: 0"
        number preco "required, default: 0 (custo)"
        number precoVenda "default: 0 (venda)"
        string_array tamanhos "default: ['U']"
    }

    PEDIDO {
        ObjectId _id PK
        string cliente "required, trim"
        object endereco "cep, logradouro, bairro, cidade, estado"
        number totalFinal "required, min: 0"
        string status "enum: Pendente | Pago | Enviado | Cancelado"
        date createdAt "timestamps"
        date updatedAt "timestamps"
    }

    ITEM_PEDIDO {
        number produtoId FK "referência lógica a PRODUTO.id"
        string nome "required (snapshot da venda)"
        number quantidade "required, min: 1"
        number precoUnitario "required (snapshot da venda)"
        number subtotal "required"
    }

    PEDIDO ||--|{ ITEM_PEDIDO : "possui subdocumentos embutidos"
    PRODUTO ||--o{ ITEM_PEDIDO : "referenciado por produtoId"
```

### Dicionário das Coleções Principais

#### 1. Coleção `usuarios` (`models/usuario/Usuario.js`)

| Campo | Tipo | Restrições e Regras | Descrição |
|---|---|---|---|
| `_id` | `ObjectId` | PK automática | Identificador único nativo do MongoDB. |
| `nome` | `String` | `required: true` | Nome de exibição do usuário/operador. |
| `email` | `String` | `required: true`, `unique: true`, `lowercase: true` | E-mail de login com índice único e normalização para minúsculas. |
| `senha` | `String` | `required: true`, `select: false` | Hash `bcrypt` (cost 10); omitido por padrão em consultas `find()`. |
| `role` | `String` | `enum: ['admin', 'vendedor']`, `default: 'vendedor'` | Perfil de autorização RBAC. |
| `createdAt` / `updatedAt` | `Date` | `timestamps: true` | Datas de criação e última atualização do registro. |

#### 2. Coleção `produtos` (`models/produto/Produto.js`)

| Campo | Tipo | Restrições e Regras | Descrição |
|---|---|---|---|
| `_id` | `ObjectId` | PK automática | Identificador interno do documento. |
| `id` | `Number` | `required: true`, `unique: true` | Código numérico único de negócio utilizado nas rotas e itens de pedido. |
| `nome` | `String` | `required: true` | Descrição comercial da peça infantil. |
| `categoria` | `String` | `required: true` | Categoria para agrupamento e filtro no PDV. |
| `quantidade` | `Number` | `required: true`, `default: 0` | Saldo físico disponível em estoque. |
| `preco` | `Number` | `required: true`, `default: 0` | Preço de custo unitário (base para cálculo do Valor em Estoque). |
| `precoVenda` | `Number` | `required: false`, `default: 0` | Preço de venda ao consumidor no PDV (`precoVenda \|\| preco`). |
| `tamanhos` | `[String]` | `default: ['U']` | Grade de tamanhos disponíveis da peça. |

#### 3. Coleção `pedidos` (`models/pedido/Pedido.js`)

| Campo | Tipo | Restrições e Regras | Descrição |
|---|---|---|---|
| `_id` | `ObjectId` | PK automática | Identificador único do pedido (usado nas rotas `/:id`). |
| `cliente` | `String` | `required: true`, `trim: true` | Nome do cliente comprador. |
| `endereco` | `Object` | Subdocumento opcional (`cep`, `logradouro`, `bairro`, `cidade`, `estado`) | Dados de destino informados no checkout. |
| `itens` | `[ItemPedidoSchema]` | Array de subdocumentos (`_id: false`) | Lista de itens vendidos contendo `produtoId` (`Number`, `required`), `nome` (`String`, `required`), `quantidade` (`Number`, `required`, `min: 1`), `precoUnitario` (`Number`, `required`) e `subtotal` (`Number`, `required`). |
| `totalFinal` | `Number` | `required: true`, `min: 0` | Valor total calculado dos itens do pedido. |
| `status` | `String` | `enum: ['Pendente', 'Pago', 'Enviado', 'Cancelado']`, `default: 'Pendente'` | Estado atual do pedido (gravado como `'Pago'` no checkout do PDV). |
| `createdAt` / `updatedAt` | `Date` | `timestamps: true` | Carimbo de data/hora utilizado nos filtros e gráficos do dashboard. |

### Relacionamentos e Regras de Integridade

- **Relacionamento Pedido ↔ Produto com Snapshot Histórico:** cada elemento de `Pedido.itens` referencia `Produto.id` através do campo numérico `produtoId` e armazena cópia imutável de `nome`, `precoUnitario` e `subtotal` da venda. Isso garante integridade contábil dos relatórios históricos mesmo que o produto seja editado ou removido futuramente.
- **Unicidade de Chaves de Negócio:** garantida por índices únicos no MongoDB em `usuarios.email` e `produtos.id`, com tratamento de erro de chave duplicada (`code === 11000`) nos serviços para retorno de mensagens claras de domínio.
- **Consistência de Estoque no Checkout e no Estorno:** o `PedidoService.processarCheckout` impede vendas sem itens ou com quantidade solicitada superior a `produto.quantidade`, subtraindo o saldo antes de persistir o pedido. Na operação inversa (`PedidoService.deletarPedido`), o serviço percorre `pedido.itens`, localiza cada produto correspondente e soma novamente as quantidades antes de remover o documento do pedido.

---

## 8. DEPLOY DA APLICAÇÃO

### Plataforma utilizada

O sistema utiliza uma arquitetura **Dual-Deploy** automatizada via **GitHub Actions**:
1. **Ambiente Principal de Produção (AWS — `us-east-2`):** infraestrutura completa em nuvem combinando Amazon CloudFront, Amazon S3, Amazon EC2, AWS Systems Manager (SSM) e IAM OIDC, orquestrada pelo workflow `.github/workflows/pipeline.yml`.
2. **Ambiente Secundário (Render):** hospedagem estática da SPA no GitHub Pages integrada ao Web Service Node.js no Render, com suítes de teste contínuo executadas pelo workflow `.github/workflows/ci.yml` e deploy gerenciado pelas integrações nativas do GitHub Pages e do Render.

### Serviços utilizados

| Camada | Serviço / Recurso | Função em Produção |
|---|---|---|
| **CDN e HTTPS** | Amazon CloudFront (`E2JLE832INBXOW`) | Entrada pública HTTPS (`TLSv1.2_2021`), entrega da SPA com baixa latência e roteamento reverso de `/api/*` para a EC2. |
| **Front-end Estático** | Amazon S3 (`borbolelala-site-585626734838`) | Hospedagem privada dos artefatos compilados pelo Vite (`dist/`), acessíveis exclusivamente pelo CloudFront via Origin Access Control (OAC). |
| **Artefatos e Backups** | Amazon S3 (`borbolelala-artifacts-585626734838`) | Armazenamento versionado dos pacotes de release (`releases/<sha>.tgz`), scripts de bootstrap e backups com política de ciclo de vida (30 dias). |
| **Computação / API** | Amazon EC2 `t4g.micro` ARM64 (`i-08d1736e367df9290`, EIP `13.59.31.22`) | Instância Amazon Linux 2023 executando **Nginx** (porta 80 restrita ao CloudFront) e a API **Node.js 20** gerenciada por **`systemd`** (`borbolelala-api.service` em `127.0.0.1:3000`). |
| **Orquestração e Segredos** | AWS Systems Manager (SSM) | **Run Command** para implantação remota sem SSH/porta 22 e **Parameter Store** (`SecureString`) para injeção segura de variáveis de ambiente. |
| **Identidade CI/CD** | AWS IAM OIDC (`gha-borbolelala-deploy`) | Autenticação federada entre GitHub Actions e AWS sem uso de chaves estáticas (`AWS_ACCESS_KEY_ID`). |
| **Controle de Custos** | AWS Budgets (`borbolelala-monthly`) | Orçamento mensal de US$ 80 com alertas em US$ 20 e US$ 60 e ação automática `STOP_EC2_INSTANCES` armada (`STANDBY`). |
| **Ambiente Secundário** | GitHub Pages + Render | Front-end estático publicado no GitHub Pages e API Node.js hospedada no Render. |

### Configuração do ambiente e fluxo de CI/CD

O pipeline `.github/workflows/pipeline.yml` executa sete estágios encadeados a cada push na branch `main`:
1. **Gates de Pré-Build e Qualidade (`vars-check`, `lock-check`, `lint`, `test-back`, `test-front`, `build-front`):** valida a presença das variáveis e segredos de repositório, verifica a integridade dos `package-lock.json` (`npm@10 ci --dry-run`), executa o ESLint, roda os 80 testes do backend e os 66 testes do frontend, compila o bundle de produção com `VITE_API_URL` apontando para o CloudFront e inspeciona o diretório `dist/` garantindo ausência de vazamento de segredos.
2. **Publicação do Front-end:** sincroniza `frontend/dist` com o bucket S3 privado aplicando cache imutável de 1 ano para assets com hash e `no-cache` para `index.html`, seguido de invalidação na distribuição CloudFront.
3. **Implantação Atômica da API com Pré-Flight (`scripts/deploy.sh` + `/opt/borbolelala/bin/deploy.sh`):** empacota o backend, envia `releases/<sha>.tgz` ao S3 e dispara um comando SSM para a EC2. No servidor, o script extrai a release em `/opt/borbolelala/releases/<sha>`, instala dependências (`npm ci --omit=dev`), reconstrói `/opt/borbolelala/.env` (`0600`) a partir do SSM Parameter Store e sobe uma instância transitória na porta **`:3001`** (`systemd-run`) para validar o boot (**pré-flight**). Somente se `:3001` responder online, o symlink `/opt/borbolelala/current` é trocado atomicamente (`mv -Tf`), o serviço `borbolelala-api` é reiniciado na porta `:3000`, o health check final é confirmado e releases antigas são podadas (mantendo as 5 mais recentes).
4. **Smoke Test Pós-Deploy e Auto-Rollback (`scripts/smoke.sh` e `scripts/rollback.sh`):** executa 9 verificações HTTP reais contra o domínio público do CloudFront. Caso o step da API falhe, o job aciona automaticamente o rollback para a release anterior.

```mermaid
flowchart TD
    Push[Push na branch main] --> Gates[Jobs de Gate: vars-check · lock-check · lint · jest 80 · vitest 66 · vite build]
    Gates -->|Todos aprovados| OIDC[GitHub Actions assume role IAM via OIDC]
    OIDC --> S3Sync[Sync frontend/dist -> S3 Site + CloudFront Invalidation]
    OIDC --> S3Rel[Upload tarball backend -> S3 Artifacts]
    S3Rel --> SSM[SSM SendCommand -> EC2 i-08d1736e367df9290]
    SSM --> Preflight[npm ci --omit=dev + .env do SSM + Pré-flight em :3001]
    Preflight -->|Sucesso| Switch[Troca atômica symlink current + restart systemd :3000]
    Preflight -->|Falha| Abort[Aborta sem afetar release em produção]
    Switch --> Smoke[Smoke Test Externo: 9 verificações HTTP no CloudFront]
```

### Banco de dados em produção

Em produção, o sistema utiliza o **MongoDB Atlas (Cluster M0)** na região **`sa-east-1` (AWS São Paulo)**, banco de dados **`borbolelala-estoque`**. A comunicação entre a EC2/Render e o cluster ocorre exclusivamente sob criptografia TLS (`mongodb+srv://`), utilizando usuário de aplicação com escopo restrito (`readWrite` apenas no banco `borbolelala-estoque`) e controle de rede por IP Allowlist.

### Endereço da aplicação

- **Link do sistema publicado:** https://d2y30bnb7dce2o.cloudfront.net/
- **Endpoint da API (AWS CloudFront):** https://d2y30bnb7dce2o.cloudfront.net/api
- **Endpoint secundário da API (Render):** https://threep-1-frontend.onrender.com

---

## 9. SEGURANÇA DA APLICAÇÃO

A segurança foi desenhada em múltiplas camadas (**Defesa em Profundidade**), cobrindo aplicação, banco de dados, borda de rede e pipeline de entrega contínua:

- **Autenticação Stateless (JWT):** implementada com `jsonwebtoken` no login (`POST /api/login`). O token é assinado com segredo de alta entropia, expira em 8 horas e carrega `id` e `role` do usuário. O middleware `verificarToken` (`middlewares/authMiddleware.js`) exige o cabeçalho `Authorization: Bearer <token>` e restringe explicitamente o algoritmo aceito para `['HS256']`, mitigando ataques de *algorithm confusion* (`none`).
- **Controle de Acesso Baseado em Papéis (RBAC):** o schema `Usuario` restringe perfis a `admin` e `vendedor`. O middleware `apenasAdmin` bloqueia operadores comuns de executar ações críticas como cadastrar novos usuários (`POST /api/usuarios`), editar ou excluir produtos (`PUT/DELETE /api/produtos/:id`) e alterar status ou excluir pedidos (`PUT/DELETE /api/pedidos/:id`).
- **Criptografia de Senhas e Gestão de Segredos:**
  - Senhas de usuários jamais são salvas em texto puro: o `UsuarioService` aplica hash `bcrypt` com *cost factor* 10 antes de persistir, e o schema Mongoose define `select: false` no campo `senha`. A credencial administrativa padrão foi rotacionada para uma chave aleatória forte de 32 caracteres.
  - Em produção na AWS, segredos (`JWT_SECRET`, `MONGODB_URI`, `SUPER_FRETE_TOKEN`, `SUPER_FRETE_URL` e header `origin-verify`) são armazenados criptografados com KMS no **AWS SSM Parameter Store** (`SecureString`) e renderizados na EC2 em `/opt/borbolelala/.env` com permissão estrita `0600` (`root:root`).
  - O pipeline CI/CD utiliza **IAM OIDC** (sem chaves AWS estáticas) e possui uma guarda que falha o build caso qualquer nome de variável secreta apareça no bundle compilado do frontend.
- **HTTPS, Isolamento de Origem e Proteção de Borda (CloudFront + Nginx):**
  - Todo o tráfego externo ocorre sob **HTTPS (TLS 1.2+)** no CloudFront (`redirect-to-https`). O bucket S3 do frontend é 100% privado (`BlockPublicAccess`) e servido exclusivamente via Origin Access Control (OAC).
  - A instância EC2 não possui porta SSH (`22`) aberta no Security Group; a porta `80` aceita conexões apenas da *Managed Prefix List* oficial do CloudFront, e o Nginx valida um cabeçalho secreto `X-Origin-Verify` de 48 caracteres (`map_hash_bucket_size 128`) em modo *fail-closed*, descartando qualquer tentativa de acesso direto ao IP da instância.
  - O Nginx aplica *rate limiting* (`30r/s`), oculta versão do servidor (`server_tokens off`), adiciona `X-Content-Type-Options: nosniff` e bloqueia na borda (`HTTP 403`) rotas de cadastro público e de emissão/impressão de etiquetas tarifadas da SuperFrete, enquanto a Response Headers Policy do CloudFront injeta os cabeçalhos de segurança `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY` e `Referrer-Policy: strict-origin-when-cross-origin`.
- **Proteção contra Injeção (NoSQL Injection) e Redução de Superfície:**
  - Validação estrutural e tipagem forte nos schemas Mongoose (`runValidators: true`), conversão segura de erros de cast e validação no middleware central `errorHandler.js` (que oculta *stack traces* fora de ambiente de desenvolvimento).
  - Desativação automática da interface Swagger (`/api-docs`) quando `NODE_ENV === 'production'` e remoção de credenciais reais dos exemplos de documentação.
- **Backup e Menor Privilégio no Banco de Dados:** replicação nativa de 3 nós no MongoDB Atlas, usuário de aplicação restrito a `readWrite` apenas no banco `borbolelala-estoque`, proibição de execução de `seed.js` em produção e rotina documentada de dump lógico comprimido (`mongodump --gzip`) para o bucket S3 de artefatos (com criptografia em repouso SSE-S3 AES-256) e retenção de 30 dias.

---

## 10. TESTES REALIZADOS

A estratégia de verificação do projeto combina **146 testes automatizados de código** (80 no Back-end e 66 no Front-end), gates estáticos de infraestrutura/CI e **9 verificações de smoke test** em produção após cada deploy.

### 10.1 Testes Unitários, Funcionais e de Integração do Back-end (Jest + Supertest)

Executados via `JWT_SECRET=test NODE_ENV=test npx jest`, totalizando **12 suítes e 80 testes aprovados (100% pass)**, utilizando mocks para Mongoose e Axios de forma a garantir execução determinística e sem efeitos colaterais em rede ou banco de produção:

| Suíte de Teste | Tipo | Cenários Cobertos |
|---|---|---|
| `__tests__/controllers/UsuarioController.test.js` | Unitário | Login com sucesso, falha de credenciais (`401`) e registro de usuários (`201`/`400`). |
| `__tests__/controllers/ProdutoController.test.js` | Unitário | Listagem, busca por ID, criação (`201`), atualização e exclusão (`200`/`404`) de produtos. |
| `__tests__/controllers/PedidoController.test.js` | Unitário | Criação de pedidos no checkout, listagem de histórico, atualização de status e exclusão. |
| `__tests__/controllers/FreteController.test.js` | Unitário | Cotação de frete, geração de etiqueta e impressão com tratamento de erros de validação. |
| `__tests__/services/UsuarioService.test.js` | Funcional | Criptografia `bcrypt`, rejeição de e-mail duplicado e geração de payload JWT. |
| `__tests__/services/ProdutoService.test.js` | Funcional | Regras de CRUD, tratamento de erro `11000` (ID duplicado) e validação de produto inexistente. |
| `__tests__/services/PedidoService.test.js` | Funcional | Baixa automática de estoque no checkout, erro de estoque insuficiente e estorno de itens ao excluir pedido. |
| `__tests__/services/FreteService.test.js` | Funcional | Formatação de payload para SuperFrete (`calculator`, `cart`, `tag/print`) e tratamento de erros da API externa. |
| `__tests__/middlewares/authMiddleware.test.js` | Unitário / Seg. | Bloqueio de requisições sem token (`401`), token inválido/expirado (`401`) e perfil não-admin (`403`). |
| `__tests__/middlewares/errorHandler.test.js` | Unitário | Formatação padronizada de `ValidationError`, `CastError`, `JsonWebTokenError` e erros `500`. |
| `__tests__/routes/authRoutes.test.js` | Integração HTTP | Testes com Supertest validando proteção JWT/RBAC real nas rotas `/api/usuarios` e `/api/frete/*`. |
| `__tests__/health.test.js` | Integração HTTP | Inicialização do app Express (`server.js`) e contrato da rota de saúde `GET /`. |

### 10.2 Testes de Interface e Componentes do Front-end (Vitest + React Testing Library)

Executados em `frontend/` via `npx vitest run`, totalizando **6 suítes e 66 testes aprovados (100% pass)** em ambiente JSDOM:

| Suíte de Teste | Tipo | Cenários Cobertos |
|---|---|---|
| `frontend/src/__tests__/App.test.jsx` | Interface / Fluxo | Renderização do layout principal, barra de navegação responsiva, controle de sessão e logout. |
| `frontend/src/__tests__/Login.test.jsx` | Interface / Fluxo | Preenchimento de credenciais, submissão de login, gravação do token e exibição de mensagens de erro. |
| `frontend/src/__tests__/Pdv.test.jsx` | Interface / Funcional | Filtro por categorias, adição/remoção no carrinho, limite de estoque, cálculo de frete e checkout. |
| `frontend/src/__tests__/Estoque.test.jsx` | Interface / Funcional | Listagem do catálogo, busca por nome, abertura do formulário de criação/edição, exclusão e redirect `401`. |
| `frontend/src/__tests__/Relatorios.test.jsx` | Interface / Funcional | Cálculo de KPIs, filtros de período (7d, 30d, datas), busca em tempo real, gráficos Recharts e exclusão de pedido. |
| `frontend/src/__tests__/ModalConfirmacao.test.jsx` | Componente | Renderização condicional do modal, disparo de callbacks de confirmação e cancelamento. |

### 10.3 Gates Estáticos, Contrato de Autenticação e Smoke Tests de Produção

- **Análise Estática e Build:** `npx eslint .` (0 erros, 0 warnings), `npx vite build` (compilação limpa do bundle de produção), `scripts/check-npm-lock.sh` (sincronia estrita de lockfiles com `npm@10 ci --dry-run`) e `scripts/aws/05-static-check.sh` (validação de scripts AWS, `user-data.sh` e configuração Nginx).
- **Verificação de Contrato de Autenticação (`scripts/verify-auth.sh`):** valida em ambiente publicado que `POST /api/usuarios`, `POST /api/frete/etiqueta` e `POST /api/frete/imprimir` recusam chamadas anônimas com `HTTP 401`, enquanto `POST /api/frete` permanece acessível para cotação.
- **Pré-Flight e Smoke Test de Produção (`scripts/smoke.sh`):** a cada deploy na AWS, o servidor valida o processo em `:3001` antes da troca do symlink e, em seguida, o runner do GitHub Actions executa **9 verificações automatizadas** contra `https://d2y30bnb7dce2o.cloudfront.net`:
  1. `GET /` retorna `200` (SPA carregada via CloudFront/S3).
  2. `GET /pdv` retorna `200` (suporte a deep-link da SPA).
  3. `GET /estoque` retorna `200` (suporte a deep-link da SPA).
  4. `GET /api/produtos` sem token retorna `401` (proteção JWT ativa).
  5. `POST /api/login` com credencial de smoke retorna `200` e token JWT válido.
  6. `POST /api/usuarios` retorna `403` (bloqueio de borda Nginx ativo).
  7. `POST /api/frete/etiqueta` retorna `403` (proteção de rota tarifada na borda).
  8. `POST /api/frete/imprimir` retorna `403` (proteção de rota tarifada na borda).
  9. `GET /api/produtos` autenticado (`Authorization: Bearer`) verifica a ausência do cabeçalho `Access-Control-Allow-Origin` na resposta da borda — qualquer presença do cabeçalho reprova a checagem, assim como ausência de resposta HTTP (DNS/TLS/timeout); sem token válido a checagem é pulada (`SKIP`).

---

## 11. MANUAL DE INSTALAÇÃO

Siga o passo a passo abaixo para instalar e executar o projeto completo em ambiente local de desenvolvimento. Mais detalhes operacionais e de uso das telas estão disponíveis no arquivo [`MANUAL.md`](./MANUAL.md).

### Pré-requisitos

- **Node.js** versão `20.x` LTS e **npm** instalados.
- **Git** instalado.
- Instância **MongoDB** (local na porta `27017` ou cluster gratuito no MongoDB Atlas).

### 1. Clonar o repositório

```bash
git clone https://github.com/chrissperb/3P-1-frontend.git
cd 3P-1-frontend
```

### 2. Instalar dependências

Instale as dependências do Back-end (na raiz do repositório) e, em seguida, as dependências do Front-end (na pasta `frontend/`):

```bash
# 2.1 Dependências do Back-end (raiz)
npm install

# 2.2 Dependências do Front-end
cd frontend
npm install
cd ..
```

### 3. Configurar variáveis de ambiente

Crie um arquivo `.env` na **raiz do projeto** para o Back-end:

```dotenv
PORT=3000
MONGODB_URI=mongodb://127.0.0.1:27017/borbolelala-estoque
JWT_SECRET=substitua_por_uma_chave_secreta_local_com_32_chars
SUPER_FRETE_TOKEN=seu_token_de_sandbox_ou_producao_superfrete
SUPER_FRETE_URL=https://sandbox.superfrete.com
```

Crie também um arquivo `frontend/.env` para apontar o Front-end para a API local:

```dotenv
VITE_API_URL=http://localhost:3000/api
```

### 4. Executar o banco de dados

Certifique-se de que o serviço do MongoDB local esteja em execução (ou que o IP da sua máquina esteja liberado no MongoDB Atlas).

Caso esteja utilizando um **banco de dados local novo e vazio**, você pode popular os produtos iniciais e o usuário administrador de desenvolvimento executando uma única vez:

```bash
node seed.js
```

*(Atenção: utilize `seed.js` exclusivamente em banco local de desenvolvimento; nunca o execute contra o banco de produção).*

### 5. Iniciar aplicação

Abra dois terminais na raiz do projeto:

**Terminal 1 — Iniciar o servidor Back-end (`http://localhost:3000`):**

```bash
npm run dev
# ou, em modo padrão:
npm start
```

**Terminal 2 — Iniciar o servidor Front-end (`http://localhost:5173`):**

```bash
cd frontend
npm run dev
```

Acesse **`http://localhost:5173`** no navegador. Em desenvolvimento local, a documentação interativa da API (Swagger) também estará disponível em `http://localhost:3000/api-docs`.

Para executar todas as verificações de qualidade localmente:

```bash
# Testes do Back-end (Jest)
JWT_SECRET=test NODE_ENV=test npx jest

# Testes, Lint e Build do Front-end (Vitest / ESLint / Vite)
cd frontend && npx vitest run && npx eslint . && npx vite build
```

---

## 12. MANUAL DE MANUTENÇÃO

### 12.1 Atualizações

- **Atualização Contínua via CI/CD (Fluxo Padrão):** qualquer alteração aprovada e mesclada na branch `main` dispara automaticamente o workflow `.github/workflows/pipeline.yml`. Se todos os gates (lockfiles, lint, 80 testes backend, 66 testes frontend e build sem segredos) passarem, o GitHub Actions publica a nova versão do frontend no S3, invalida o cache do CloudFront, implanta a nova release da API na EC2 via SSM após validar o pré-flight em `:3001` e executa o smoke test de 9 verificações.
- **Deploy Manual de Release por CLI:** caso necessário acionar a implantação de um commit específico a partir de uma estação autorizada:
  ```bash
  AWS_REGION=us-east-2 \
  ARTIFACT_BUCKET=borbolelala-artifacts-585626734838 \
  INSTANCE_ID=i-08d1736e367df9290 \
    bash scripts/deploy.sh "<GIT_SHA>"
  ```
- **Rotação de Variáveis e Segredos de Runtime:** para atualizar parâmetros no AWS SSM Parameter Store (`JWT_SECRET`, `MONGODB_URI`, `SUPER_FRETE_TOKEN`, `SUPER_FRETE_URL`), edite um arquivo temporário `.env.deploy` com permissão `0600`, execute `AWS_REGION=us-east-2 bash scripts/aws/40-ssm-params.sh --env-file .env.deploy` e remova o arquivo temporário com `shred -u .env.deploy`.

### 12.2 Backups

- **Backups do Banco de Dados (MongoDB Atlas + S3):** o banco `borbolelala-estoque` conta com a replicação contínua do cluster Atlas M0 e com o procedimento operacional de dump lógico comprimido (`mongodump --uri "$MONGODB_URI" --gzip --archive`) enviado ao bucket privado `s3://borbolelala-artifacts-585626734838/backups/`, onde uma regra de ciclo de vida mantém os arquivos por 30 dias.
- **Restauração Segura (Restore):** em caso de necessidade de recuperação, a restauração deve ser validada primeiramente em um banco temporário (`mongorestore --gzip --archive=... --nsFrom 'borbolelala-estoque.*' --nsTo 'borbolelala-estoque_restore.*'`) antes de qualquer promoção para produção, conforme detalhado em `docs/runbook-deploy.md`.
- **Retenção de Releases de Aplicação:** a instância EC2 conserva em `/opt/borbolelala/releases/` as últimas 5 versões implantadas, e o bucket S3 armazena os pacotes `.tgz` por 30 dias.

### 12.3 Logs

A instância EC2 não expõe SSH; toda inspeção operacional é feita via **AWS Systems Manager (SSM Session Manager)**:

```bash
# Abrir sessão segura na instância EC2
aws ssm start-session --target i-08d1736e367df9290 --region us-east-2

# Consultar status e logs em tempo real da API Node.js (systemd)
sudo systemctl status borbolelala-api --no-pager
sudo journalctl -u borbolelala-api -n 100 --no-pager
sudo journalctl -u borbolelala-api -f

# Consultar logs de acesso e erro do proxy reverso Nginx
sudo tail -n 100 /var/log/nginx/borbolelala_access.log
sudo tail -n 100 /var/log/nginx/borbolelala_error.log
```

Os logs de integração, testes, deploy e smoke test ficam registrados na aba **Actions** do repositório no GitHub, e o histórico de comandos remotos pode ser auditado no console do **AWS SSM Run Command**.

### 12.4 Correção de erros

- **Proteção contra Deploy Quebrado (Pré-Flight `:3001`):** se uma nova versão apresentar erro de sintaxe, dependência ausente ou falha de inicialização, o pré-flight na porta `:3001` falha, registra as últimas 80 linhas do `journalctl` da unidade transitória no erro do pipeline e aborta o deploy antes de alterar o symlink `/opt/borbolelala/current`, mantendo a versão anterior no ar sem interrupção.
- **Rollback Atômico em 1 Comando (< 1 minuto):** caso uma regressão seja identificada após o deploy, o retorno à versão anterior já instalada no servidor é imediato:
  ```bash
  AWS_REGION=us-east-2 INSTANCE_ID=i-08d1736e367df9290 \
    bash scripts/rollback.sh
  ```
  O script aponta `/opt/borbolelala/current` de volta para a release anterior, reinicia o `borbolelala-api.service` e aguarda confirmação do health check em `http://127.0.0.1:3000/`.
- **Validação Pós-Correção:** após qualquer intervenção, execute `bash scripts/smoke.sh "https://d2y30bnb7dce2o.cloudfront.net" "$SMOKE_EMAIL" "$SMOKE_PASSWORD"` e `bash scripts/verify-auth.sh https://threep-1-frontend.onrender.com`.

### 12.5 Monitoramento

- **Monitoramento de Disponibilidade e Saúde:** verificação externa via `GET https://d2y30bnb7dce2o.cloudfront.net/` (`200 OK`) e `GET https://d2y30bnb7dce2o.cloudfront.net/api/produtos` (`401 Unauthorized` sem token), além do health check interno `GET http://127.0.0.1:3000/` (`{"status":"online"}`) e `/health` no Nginx.
- **Monitoramento Financeiro e Kill Switch (AWS Budgets):** o orçamento `borbolelala-monthly` monitora custos continuamente com limite de **US$ 80/mês**, disparando alertas automáticos por e-mail em **US$ 20** e **US$ 60** e mantendo armada em estado `STANDBY` uma **Budget Action automática (`STOP_EC2_INSTANCES`)** ao atingir US$ 80.
- **Kill Switch Manual de Emergência:** caso seja necessário desligar a computação AWS imediatamente por segurança ou contenção de custos:
  ```bash
  # Consultar estado da instância
  AWS_REGION=us-east-2 INSTANCE_ID=i-08d1736e367df9290 bash scripts/aws/killswitch.sh --status

  # Parar a instância EC2 imediatamente
  AWS_REGION=us-east-2 INSTANCE_ID=i-08d1736e367df9290 bash scripts/aws/killswitch.sh
  ```

---

## 13. DIFICULDADES ENCONTRADAS

Durante a evolução e a entrega final do projeto, os principais desafios técnicos enfrentados e suas respectivas soluções foram:

1. **Modernização Visual para Glassmorphism e Remoção de Estilos Inline:**
   - *Desafio:* o código inicial do frontend possuía forte acoplamento de estilos inline estáticos nos componentes JSX e apresentava avisos de lint (incluindo varredura indevida do diretório gerado `coverage/`).
   - *Solução:* toda a estilização estrutural foi migrada para um Design System centralizado em `frontend/src/index.css` com estética Glassmorphism e layout responsivo *Mobile-First*, mantendo estilos inline exclusivamente onde os valores são calculados dinamicamente a partir dos dados (como cores de status e larguras proporcionais em gráficos). A configuração `frontend/eslint.config.js` e a pureza dos cálculos de data em `Relatorios.jsx` foram ajustadas até atingir zero erros e zero warnings no ESLint.
2. **Integração com a API SuperFrete, Bloqueio de CORS e Proteção de Credenciais:**
   - *Desafio:* chamadas diretas do navegador para a API da SuperFrete eram bloqueadas por política de CORS e exporiam o `SUPER_FRETE_TOKEN` no bundle público do cliente, além do risco financeiro de acionamento indevido das rotas de compra de etiqueta.
   - *Solução:* implementação do `FreteService.js` no backend atuando como proxy autenticado server-side, adição de proteção JWT nas rotas de etiqueta/impressão e bloqueio explícito (`HTTP 403`) dessas rotas tarifadas na borda Nginx da AWS.
3. **Coexistência Dual-Deploy (AWS e GitHub Pages/Render) com Banco Compartilhado:**
   - *Desafio:* implantar a nova infraestrutura AWS (`us-east-2`) mantendo em pleno funcionamento o ambiente existente no GitHub Pages + Render sobre o mesmo cluster MongoDB Atlas M0 (`sa-east-1`), sem perda de dados nem invalidação de acessos.
   - *Solução:* adoção de contrato de schema retrocompatível, proibição de execução de `seed.js` em pipelines de deploy, preservação das regras de rede do Render no Atlas e isolamento de segredos de runtime no AWS SSM Parameter Store.
4. **Hardening de Segurança e Remediação de Exposição no Swagger (Achado F1):**
   - *Desafio:* durante a auditoria de segurança do go-live, identificou-se que a rota `/api-docs` do Swagger permanecia acessível em produção e exibia exemplos com a credencial administrativa padrão.
   - *Solução:* o `server.js` foi alterado para montar o Swagger exclusivamente quando `NODE_ENV !== 'production'`, os exemplos das rotas foram substituídos por dados fictícios (`admin@exemplo.invalid`), a senha do administrador no MongoDB Atlas foi rotacionada para uma senha aleatória forte de 32 caracteres e o segredo `SMOKE_PASSWORD` do GitHub Actions foi atualizado em sincronia.
5. **Permissão IAM de Deploy via SSM e Precedência de Ambiente no Pré-Flight (`:3001`):**
   - *Desafio:* nas primeiras execuções reais do deploy AWS no GitHub Actions, ocorreram dois obstáculos operacionais: (a) a role OIDC tinha permissão `ssm:SendCommand` condicionada à tag da instância EC2, mas a API da AWS exige permissão explícita também sobre o ARN do documento `AWS-RunShellScript` (que não possui a tag); e (b) o serviço transitório de pré-flight iniciado via `systemd-run` recebia `Environment=PORT=3001` junto com `EnvironmentFile=/opt/borbolelala/.env` (que continha `PORT=3000`), e na especificação do `systemd` o `EnvironmentFile` sobrescreve `Environment=`, fazendo o pré-flight tentar subir na porta `3000` em vez da `3001`.
   - *Solução:* adição do statement `DeployDocument` autorizando `arn:aws:ssm:us-east-2::document/AWS-RunShellScript` na policy IAM + script IaC (`10-iam-oidc.sh`), remoção de `PORT`/`NODE_ENV` do `.env` renderizado e invocação explícita de `/usr/bin/env PORT=3001 NODE_ENV=production /usr/bin/node server.js` no `deploy/bin/deploy.sh`, além de adição de retry (`wait_health 10x3s`) no script de rollback, resultando em deploy e smoke test 100% verdes.

---

## 14. MELHORIAS FUTURAS

Com a base Fullstack e a infraestrutura em nuvem consolidadas, as seguintes evoluções estão mapeadas para os próximos ciclos do produto:

- **Endurecimento Adicional de Segurança (Backlog F2 a F7):**
  - *F2:* exigir perfil `apenasAdmin` também na rota de criação de produtos (`POST /api/produtos`) e aplicar *allowlist* estrita de campos editáveis (DTO) na atualização de produtos.
  - *F3 e F4:* implementar *rate limiting* no nível da aplicação Express por IP de cliente real (`X-Forwarded-For` confiável) nas rotas `POST /api/login` e `POST /api/frete`.
  - *F5:* evoluir o ciclo de vida do JWT com validação de claims `iss`/`aud`, tokens de curta duração combinados a *Refresh Token* e lista de revogação.
  - *F6:* implementar registro de auditoria, chave de idempotência e validação de propriedade do pedido antes de liberar as rotas de emissão e impressão de etiquetas da SuperFrete na borda AWS.
  - *F7:* restringir a política de `cors()` no Express apenas aos domínios oficiais dos frontends e desabilitar o cabeçalho `x-powered-by`.
- **Transações ACID Multi-Documento no Checkout e Persistência do Frete no Total:** utilizar sessões transacionais do MongoDB (`mongoose.startSession()` / `withTransaction`) juntamente com decremento condicional atômico (`$inc` com filtro `quantidade: { $gte: qtd }`) para garantir atomicidade absoluta em vendas simultâneas, além de persistir o valor do frete selecionado dentro do documento `Pedido` compondo o `totalFinal`.
- **Paginação Server-Side e Índices Compostos:** adicionar paginação (`limit`/`skip` ou cursor) e filtros diretamente nas consultas `GET /api/pedidos` e `GET /api/produtos`, bem como índice em `pedidos.createdAt` e `pedidos.status`, preparando o sistema para grandes volumes históricos.
- **Domínio Customizado e HTTPS Ponta a Ponta na Origem:** associar um domínio próprio no Amazon Route 53 com certificado gerenciado pelo AWS Certificate Manager (ACM) no CloudFront e habilitar TLS também no trecho entre o CloudFront e o Nginx da EC2.

---

## 15. CONCLUSÃO

O desenvolvimento e a implantação do sistema **Borbolêlalá Moda Infantil** cumpriram integralmente os objetivos propostos para a disciplina, transformando uma necessidade real de controle de vendas e estoque em uma solução Fullstack completa, testada, documentada e em operação na nuvem.

### Conhecimentos adquiridos

Ao longo do projeto, foram exercitados e consolidados na prática conceitos fundamentais de Engenharia de Software e Arquitetura de Sistemas:
- Construção de interfaces reativas modernas com **React 19 e Vite**, gerenciamento de estado no cliente, visualização de dados com **Recharts** e organização de estilos responsivos com **CSS Glassmorphism**.
- Projeto e implementação de **APIs RESTful em Node.js e Express** estruturadas em camadas (**MVC + Services**), integração segura com APIs de terceiros (**SuperFrete** e **ViaCEP**) via padrão *Backend Proxy* e modelagem de dados orientada a documentos com **Mongoose e MongoDB Atlas**.
- Aplicação prática de **Segurança de Aplicações (AppSec)** e **DevSecOps**: autenticação JWT, autorização RBAC, hash de senhas com `bcrypt`, proteção de borda com Nginx e CloudFront, federação de identidade **OIDC**, gerenciamento de segredos com **AWS SSM Parameter Store** e resposta a incidentes com rotação de credenciais.
- Cultura de qualidade e automação: escrita de **146 testes automatizados** (Jest, Supertest, Vitest e Testing Library), construção de pipelines de CI/CD no **GitHub Actions**, implantação atômica com *pré-flight*, *smoke tests* automatizados, *rollback* rápido e governança financeira em nuvem com **AWS Budgets e Kill Switch**.

### Resultados alcançados

O sistema encontra-se publicado e operacional em produção na AWS (`https://d2y30bnb7dce2o.cloudfront.net/`), integrado ao banco de dados em nuvem MongoDB Atlas, com 100% das suítes de testes automatizados (80 testes de backend e 66 de frontend) e gates de qualidade aprovados, entregando uma plataforma rápida, segura e pronta para apoiar a operação diária da loja.

---

## 16. REFERÊNCIAS

- **AMAZON WEB SERVICES (AWS).** *Amazon CloudFront, Amazon S3, Amazon EC2, AWS Systems Manager & IAM OIDC Documentation*. Disponível em: https://docs.aws.amazon.com/. Acesso em: nov./dez. 2026.
- **EXPRESS.JS.** *Express — Fast, unopinionated, minimalist web framework for Node.js (v5.x Documentation)*. Disponível em: https://expressjs.com/. Acesso em: nov./dez. 2026.
- **GITHUB.** *GitHub Actions Documentation — Security hardening for GitHub Actions (OpenID Connect)*. Disponível em: https://docs.github.com/en/actions. Acesso em: nov./dez. 2026.
- **JEST.** *Jest — Delightful JavaScript Testing Framework Documentation*. Disponível em: https://jestjs.io/docs/getting-started. Acesso em: nov./dez. 2026.
- **MONGODB, INC.** *MongoDB Manual (v8.0) & MongoDB Atlas Documentation*. Disponível em: https://www.mongodb.com/docs/. Acesso em: nov./dez. 2026.
- **MONGOOSE.** *Mongoose ODM v9.x Official Guides and API Reference*. Disponível em: https://mongoosejs.com/docs/guide.html. Acesso em: nov./dez. 2026.
- **NGINX.** *NGINX Documentation — HTTP Load Balancing, Reverse Proxy and Rate Limiting*. Disponível em: https://nginx.org/en/docs/. Acesso em: nov./dez. 2026.
- **NODE.JS.** *Node.js v20 LTS Documentation*. Disponível em: https://nodejs.org/docs/latest-v20.x/api/. Acesso em: nov./dez. 2026.
- **OWASP FOUNDATION.** *OWASP API Security Top 10 & REST Security Cheat Sheet*. Disponível em: https://owasp.org/www-project-api-security/. Acesso em: nov./dez. 2026.
- **REACT.** *React 19 Official Documentation*. Disponível em: https://react.dev/. Acesso em: nov./dez. 2026.
- **RECHARTS.** *Recharts — A composable charting library built on React components*. Disponível em: https://recharts.org/. Acesso em: nov./dez. 2026.
- **SUPERFRETE.** *Documentação da API SuperFrete — Cotação e Logística*. Disponível em: https://superfrete.readme.io/. Acesso em: nov./dez. 2026.
- **VITE.** *Vite Next Generation Frontend Tooling Documentation*. Disponível em: https://vite.dev/. Acesso em: nov./dez. 2026.
- **VITEST.** *Vitest — Next Generation Testing Framework powered by Vite*. Disponível em: https://vitest.dev/. Acesso em: nov./dez. 2026.
