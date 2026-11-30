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
-- Data for Name: accesibilidad; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: aceras; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: carreteras; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: edificios; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--

INSERT INTO sanjose.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (2000001, 2, 'DEMO replicación', NULL, NULL, 3, '0103000020F71400000100000005000000F04EB99FF31B1B410868921CDA7B3141F04EB99FF31B1B416ED1B6C51B7C31417A7F0858EB1C1B416ED1B6C51B7C31417A7F0858EB1C1B410868921CDA7B3141F04EB99FF31B1B410868921CDA7B3141');
INSERT INTO sanjose.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (2000002, 2, 'DEMO replicación', NULL, NULL, 3, '0103000020F71400000100000005000000F04EB99FF31B1B410868921CDA7B3141F04EB99FF31B1B416ED1B6C51B7C31417A7F0858EB1C1B416ED1B6C51B7C31417A7F0858EB1C1B410868921CDA7B3141F04EB99FF31B1B410868921CDA7B3141');


--
-- Data for Name: iluminacion; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: parqueos; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: puntos_interes; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Data for Name: zonas_verdes; Type: TABLE DATA; Schema: sanjose; Owner: postgres
--



--
-- Name: seq_id; Type: SEQUENCE SET; Schema: sanjose; Owner: postgres
--

SELECT pg_catalog.setval('sanjose.seq_id', 2000002, true);


--
-- PostgreSQL database dump complete
--

