--
-- PostgreSQL database dump
--

-- Dumped from database version 16.4 (Debian 16.4-1.pgdg110+2)
-- Dumped by pg_dump version 16.4 (Debian 16.4-1.pgdg110+2)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Data for Name: accesibilidad; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: aceras; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: carreteras; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--

INSERT INTO sancarlos.carreteras (id, campus_id, nombre, tipo, superficie, geom) VALUES (3000008, 3, 'Calle a la piscina', NULL, NULL, '0102000020F714000002000000DC4EA786621C1B41A90D0E40137C3141A8D4BEB0E4191B4139582F05B67B3141');


--
-- Data for Name: edificios; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--

INSERT INTO sancarlos.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (3000005, 3, 'Comedor', NULL, NULL, 1, '0103000020F71400000100000006000000F04EB99F531B1B41635C74D9E47B31411462B209C51B1B416ED1B6C5F37B31411462B209C51B1B416ED1B6C5F37B31417A7F08584B1C1B41C637CE8ABF7B3141576C0FEED91B1B410868921CB27B3141F04EB99F531B1B41635C74D9E47B3141');
INSERT INTO sancarlos.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (3000006, 3, 'Gimnasio', NULL, NULL, 1, '0103000020F71400000100000006000000F15B6EAC191A1B415CE6C5ED017C31413A1834D48D1A1B419C73CBB8117C31419C33D087E91A1B4192792188EC7B31415BEC51396D1A1B41F3DA44B8DB7B31415BEC51396D1A1B41F3DA44B8DB7B3141F15B6EAC191A1B415CE6C5ED017C3141');
INSERT INTO sancarlos.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (3000011, 3, 'Laboratorios de Computación', NULL, NULL, NULL, '0103000020F71400000100000005000000EB2ECFC3ED1A1B4164032873287C3141111DD782641B1B41936FACC13A7C3141C8C1D9178C1B1B41A18BCE6D2A7C3141A2D3D158151B1B4191639D1C197C3141EB2ECFC3ED1A1B4164032873287C3141');
INSERT INTO sancarlos.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (3000013, 3, 'Piscina', NULL, NULL, NULL, '0103000020F7140000010000000600000034FC34EA5B191B4167284562E27B3141273B24A391191B4193B56997EA7B3141273B24A391191B4193B56997EA7B314124EF5548D6191B41CC70EB3CCE7B3141FA1A4C979A191B414736CAC6C67B314134FC34EA5B191B4167284562E27B3141');
INSERT INTO sancarlos.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (3000015, 3, 'Escuela de Ciencias Sociales', NULL, NULL, NULL, '0103000020F714000001000000070000009101EF2E53191B418070A40B907B314147C29925F5191B41B64D501AA77B314147C29925F5191B41B64D501AA77B31415A4323E31F1A1B41BF7A51AB957B31415A4323E31F1A1B41BF7A51AB957B3141F20FDC2C77191B41FB0595BC7F7B31419101EF2E53191B418070A40B907B3141');


--
-- Data for Name: iluminacion; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: parqueos; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: puntos_interes; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--

INSERT INTO sancarlos.puntos_interes (id, campus_id, nombre, tipo, descripcion, geom) VALUES (3000007, 3, 'Entrada La Bola', 'entrada', NULL, '0101000020F7140000CACE442CF11C1B415067B965AF7B3141');


--
-- Data for Name: zonas_verdes; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Name: seq_id; Type: SEQUENCE SET; Schema: sancarlos; Owner: postgres
--

SELECT pg_catalog.setval('sancarlos.seq_id', 3000016, true);


--
-- PostgreSQL database dump complete
--

