const express = require('express');
const router = express.Router();
const FreteController = require('../controllers/FreteController');
const { verificarToken } = require('../middlewares/authMiddleware');

router.post('/frete', FreteController.calcular);
router.post('/frete/etiqueta', verificarToken, FreteController.gerarEtiqueta);
router.post('/frete/imprimir', verificarToken, FreteController.imprimirEtiqueta);

module.exports = router;