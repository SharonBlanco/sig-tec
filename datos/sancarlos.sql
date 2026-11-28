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

INSERT INTO sancarlos.carreteras (id, campus_id, nombre, tipo, superficie, geom) VALUES (3000002, 3, 'Calle Principal', 'Pública', 'Asfalto', '0102000020F71400000600000051BB2E8B5F201B415715ECA5547B3141CE0F1C4EB81E1B4101A596038D7B31413DE22B6CF11C1B4188F2A90EE27B3141276D4D12AD1B1B41DC11FFC9527C3141C2C5F51E451A1B410DEFBC32E07C31415C50300EF2191B41DF17245D2A7D3141');


--
-- Data for Name: edificios; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: iluminacion; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: parqueos; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: puntos_interes; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Data for Name: zonas_verdes; Type: TABLE DATA; Schema: sancarlos; Owner: postgres
--



--
-- Name: seq_id; Type: SEQUENCE SET; Schema: sancarlos; Owner: postgres
--

SELECT pg_catalog.setval('sancarlos.seq_id', 3000002, true);


--
-- PostgreSQL database dump complete
--

