const express = require('express');
const request = require('supertest');
const jwt = require('jsonwebtoken');

jest.mock('../../controllers/UsuarioController', () => ({
    registrar: jest.fn((req, res) => res.status(201).json({ ok: true })),
    login: jest.fn(),
}));

jest.mock('../../controllers/FreteController', () => ({
    calcular: jest.fn((req, res) => res.status(200).json({ ok: true })),
    gerarEtiqueta: jest.fn((req, res) => res.status(200).json({ ok: true })),
    imprimirEtiqueta: jest.fn((req, res) => res.status(200).json({ ok: true })),
}));

const UsuarioController = require('../../controllers/UsuarioController');
const FreteController = require('../../controllers/FreteController');
const usuarioRoutes = require('../../routes/usuarioRoutes');
const freteRoutes = require('../../routes/freteRoutes');

const app = express();
app.use(express.json());
app.use('/api', usuarioRoutes);
app.use('/api', freteRoutes);

const SECRET = 'test';

const tokenAdmin = () => jwt.sign({ id: 'u1', role: 'admin' }, SECRET);
const tokenVendedor = () => jwt.sign({ id: 'u2', role: 'vendedor' }, SECRET);

describe('Autenticação das rotas públicas (T-005)', () => {

    beforeEach(() => {
        process.env.JWT_SECRET = SECRET;
        jest.clearAllMocks();
    });

    // a) sem token → 401
    describe('sem token', () => {
        it('POST /api/usuarios deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app).post('/api/usuarios').send({});

            expect(resposta.status).toBe(401);
            expect(UsuarioController.registrar).not.toHaveBeenCalled();
        });

        it('POST /api/frete/etiqueta deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app).post('/api/frete/etiqueta').send({});

            expect(resposta.status).toBe(401);
            expect(FreteController.gerarEtiqueta).not.toHaveBeenCalled();
        });

        it('POST /api/frete/imprimir deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app).post('/api/frete/imprimir').send({});

            expect(resposta.status).toBe(401);
            expect(FreteController.imprimirEtiqueta).not.toHaveBeenCalled();
        });
    });

    // a2) token inválido/expirado → 401 (caminho catch do middleware)
    describe('token inválido ou expirado', () => {
        it('token inválido em /api/usuarios deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app)
                .post('/api/usuarios')
                .set('Authorization', 'Bearer token-invalido')
                .send({});

            expect(resposta.status).toBe(401);
            expect(UsuarioController.registrar).not.toHaveBeenCalled();
        });

        it('token inválido em /api/frete/etiqueta deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app)
                .post('/api/frete/etiqueta')
                .set('Authorization', 'Bearer token-invalido')
                .send({});

            expect(resposta.status).toBe(401);
            expect(FreteController.gerarEtiqueta).not.toHaveBeenCalled();
        });

        it('token inválido em /api/frete/imprimir deve responder 401 e não chamar o controller', async () => {
            const resposta = await request(app)
                .post('/api/frete/imprimir')
                .set('Authorization', 'Bearer token-invalido')
                .send({});

            expect(resposta.status).toBe(401);
            expect(FreteController.imprimirEtiqueta).not.toHaveBeenCalled();
        });

        it('token expirado em /api/frete/etiqueta deve responder 401 e não chamar o controller', async () => {
            const tokenExpirado = jwt.sign({ id: 'u3', role: 'admin' }, SECRET, { expiresIn: '-1s' });
            const resposta = await request(app)
                .post('/api/frete/etiqueta')
                .set('Authorization', `Bearer ${tokenExpirado}`)
                .send({});

            expect(resposta.status).toBe(401);
            expect(FreteController.gerarEtiqueta).not.toHaveBeenCalled();
        });
    });

    // b) vendedor em /api/usuarios → 403
    it('token de vendedor em /api/usuarios deve responder 403 e não chamar o controller', async () => {
        const resposta = await request(app)
            .post('/api/usuarios')
            .set('Authorization', `Bearer ${tokenVendedor()}`)
            .send({});

        expect(resposta.status).toBe(403);
        expect(UsuarioController.registrar).not.toHaveBeenCalled();
    });

    // c) admin em /api/usuarios → 201
    it('token de admin em /api/usuarios deve responder 201 e chamar o controller', async () => {
        const resposta = await request(app)
            .post('/api/usuarios')
            .set('Authorization', `Bearer ${tokenAdmin()}`)
            .send({});

        expect(resposta.status).toBe(201);
        expect(UsuarioController.registrar).toHaveBeenCalledTimes(1);
    });

    // d) token válido em etiqueta e imprimir → 200
    it('token válido em /api/frete/etiqueta deve responder 200 e chamar o controller', async () => {
        const resposta = await request(app)
            .post('/api/frete/etiqueta')
            .set('Authorization', `Bearer ${tokenVendedor()}`)
            .send({});

        expect(resposta.status).toBe(200);
        expect(FreteController.gerarEtiqueta).toHaveBeenCalledTimes(1);
    });

    it('token válido em /api/frete/imprimir deve responder 200 e chamar o controller', async () => {
        const resposta = await request(app)
            .post('/api/frete/imprimir')
            .set('Authorization', `Bearer ${tokenVendedor()}`)
            .send({});

        expect(resposta.status).toBe(200);
        expect(FreteController.imprimirEtiqueta).toHaveBeenCalledTimes(1);
    });

    // e) cotação continua pública → 200
    it('POST /api/frete (cotação) deve continuar acessível sem token', async () => {
        const resposta = await request(app).post('/api/frete').send({});

        expect(resposta.status).toBe(200);
        expect(FreteController.calcular).toHaveBeenCalledTimes(1);
    });
});
