const express = require('express');
const router = express.Router();
const UsuarioController = require('../controllers/UsuarioController');
const { verificarToken, apenasAdmin } = require('../middlewares/authMiddleware');

/**
*@swagger
* /api/login:
*   post:
*     summary: Realiza o login no sistema
*     tags: [Autenticação]
*     description: Recebe email e senha, valida no banco e retorna um Token JWT.
*     requestBody:
*       required: true
*       content:
*         application/json:
*           schema:
*             type: object
*             properties:
*               email:
*                 type: string
*                 example: admin@exemplo.invalid
*               senha:
*                 type: string
*                 example: SenhaFicticia123
*     responses:
*       200:
*         description: Login realizado com sucesso. Retorna o Token.
*       401:
*         description: E-mail ou senha incorretos.
*/
router.post('/login', UsuarioController.login);
router.post('/usuarios', verificarToken, apenasAdmin, UsuarioController.registrar);

module.exports = router;