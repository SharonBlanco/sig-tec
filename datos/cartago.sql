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
-- Data for Name: accesibilidad; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: aceras; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: carreteras; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: edificios; Type: TABLE DATA; Schema: cartago; Owner: postgres
--

INSERT INTO cartago.edificios (id, campus_id, nombre, codigo, area, pisos, geom) VALUES (1000001, 1, 'Oficina de Compu', '', NULL, 2, '0103000020F71400000100000005000000F627EED0671B1B41040D0BC8B17B31415C2C170EC71B1B41D384F76D847B3141C036BF06241C1B41D00D3607817B31412E9E84F89B1B1B418C39AE26B97B3141F627EED0671B1B41040D0BC8B17B3141');


--
-- Data for Name: iluminacion; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: parqueos; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: puntos_interes; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Data for Name: zonas_verdes; Type: TABLE DATA; Schema: cartago; Owner: postgres
--



--
-- Name: seq_id; Type: SEQUENCE SET; Schema: cartago; Owner: postgres
--

SELECT pg_catalog.setval('cartago.seq_id', 1000003, true);


--
-- PostgreSQL database dump complete
--

