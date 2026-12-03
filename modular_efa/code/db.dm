// EFA MySQL database client built directly on rust_g's SQL pool.
// Supports clean reconnection after MySQL restarts or temporary outages
// without losing state or leaking credentials.

#define EFA_DB_QUERY_TIMEOUT 10 SECONDS
#define EFA_DB_POLL_INTERVAL 1

GLOBAL_DATUM(efa_db, /datum/efa_db_client)

/proc/get_efa_db()
	if(!GLOB.efa_db)
		GLOB.efa_db = new /datum/efa_db_client()
	return GLOB.efa_db

/datum/efa_db_result
	var/ok = FALSE
	var/offline = FALSE
	var/error = ""
	var/list/rows = list()
	var/affected_rows = 0
	var/last_insert_id = 0

/datum/efa_db_client
	var/connection_handle = null
	var/host = ""
	var/port = 3306
	var/username = ""
	var/password = ""
	var/database = ""
	var/database_override = null
	var/min_threads = 1
	var/max_threads = 10
	var/last_error = ""

/datum/efa_db_client/proc/load_config()
	host = CONFIG_GET(string/db_address) || "127.0.0.1"
	port = CONFIG_GET(number/db_port) || 3306
	username = CONFIG_GET(string/db_username) || ""
	password = CONFIG_GET(string/db_password) || ""
	database = database_override || CONFIG_GET(string/db_database) || ""
	min_threads = max(1, CONFIG_GET(number/db_min_threads) || 1)
	max_threads = max(min_threads, min(16, CONFIG_GET(number/db_max_threads) || 10))

/datum/efa_db_client/proc/disconnect()
	if(connection_handle)
		rustg_sql_disconnect_pool(connection_handle)
		connection_handle = null

/datum/efa_db_client/proc/set_database_override(new_database)
	if(database_override == new_database)
		return
	database_override = new_database
	disconnect()

/datum/efa_db_client/proc/ensure_connected()
	load_config()
	if(!host || !username || !database)
		last_error = "Параметры подключения к БД не заданы."
		return FALSE

	if(connection_handle)
		var/connected_raw = rustg_sql_connected(connection_handle)
		var/list/connected_data = null
		if(connected_raw)
			connected_data = json_decode(connected_raw)
		if(islist(connected_data) && connected_data["status"] == "ok")
			return TRUE
		disconnect()

	var/list/options = list(
		"host" = host,
		"port" = port,
		"user" = username,
		"pass" = password,
		"db_name" = database,
		"min_threads" = min_threads,
		"max_threads" = max_threads,
	)
	var/connect_raw = rustg_sql_connect_pool(json_encode(options))
	var/list/connect_data = null
	if(connect_raw)
		connect_data = json_decode(connect_raw)
	if(!islist(connect_data) || !connect_data["handle"])
		last_error = islist(connect_data) ? (connect_data["data"] || "Не удалось подключиться к MySQL.") : "Не удалось подключиться к MySQL."
		return FALSE

	connection_handle = connect_data["handle"]
	last_error = ""
	return TRUE

/datum/efa_db_client/proc/query_sync(query_text, list/params)
	var/datum/efa_db_result/res = new()
	if(!ensure_connected())
		res.offline = TRUE
		res.error = last_error || "База данных недоступна."
		return res

	var/list/safe_params = islist(params) ? params : list()
	var/job_id = rustg_sql_query_async(connection_handle, query_text, json_encode(safe_params))
	if(!job_id)
		disconnect()
		res.offline = TRUE
		res.error = "Не удалось отправить запрос в базу данных."
		return res

	var/deadline = world.time + EFA_DB_QUERY_TIMEOUT
	var/job_raw = RUSTG_JOB_NO_RESULTS_YET
	while(job_raw == RUSTG_JOB_NO_RESULTS_YET)
		if(world.time > deadline)
			disconnect()
			res.offline = TRUE
			res.error = "Превышено время ожидания ответа базы данных."
			return res
		sleep(EFA_DB_POLL_INTERVAL)
		job_raw = rustg_sql_check_query(job_id)

	var/list/decoded = null
	if(job_raw)
		decoded = json_decode(job_raw)
	if(!islist(decoded))
		disconnect()
		res.offline = TRUE
		res.error = "Некорректный ответ драйвера базы данных."
		return res

	switch(decoded["status"])
		if("ok")
			res.ok = TRUE
			res.affected_rows = decoded["affected"] || 0
			res.last_insert_id = decoded["last_insert_id"] || 0
			var/list/columns = decoded["columns"]
			if(islist(columns) && length(columns))
				var/list/col_names = list()
				for(var/list/col in columns)
					col_names += col["name"]
				var/col_count = length(col_names)
				var/list/raw_rows = decoded["rows"]
				if(islist(raw_rows))
					for(var/list/raw_row in raw_rows)
						var/list/assoc_row = list()
						for(var/i in 1 to col_count)
							assoc_row[col_names[i]] = raw_row[i]
						res.rows += list(assoc_row)
			return res
		if("offline")
			disconnect()
			res.offline = TRUE
			res.error = "Соединение с базой данных потеряно."
			return res
		else
			var/err_text = "[decoded["data"]]"
			res.error = err_text
			if(findtext(err_text, "Connection refused") || findtext(err_text, "MySQL server has gone away") || findtext(err_text, "Lost connection") || findtext(err_text, "Broken pipe") || findtext(err_text, "10061") || findtext(err_text, "10054"))
				disconnect()
				res.offline = TRUE
			return res
