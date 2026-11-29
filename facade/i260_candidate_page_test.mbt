// issues/260：candidatePage 候选处理链接入、空结果语义、多来源并集与网关穿透。

///|
fn i260_flow(next_properties : String) -> String {
  let s =
    $|{"name":"i260","displayName":"260 候选页","type":"approval",
    $| "nodes":[
    $|  {"id":"start","type":"snaker:start"},
    $|  {"id":"apply","type":"snaker:task","properties":{"assignee":"applicant"}},
    $|  {"id":"review","type":"snaker:task","properties":{"assignee":"leader"}},
    $|  {"id":"next","type":"snaker:task","properties":\{next_properties}},
    $|  {"id":"end","type":"snaker:end"}
    $| ],
    $| "edges":[
    $|  {"id":"e0","sourceNodeId":"start","targetNodeId":"apply"},
    $|  {"id":"e1","sourceNodeId":"apply","targetNodeId":"review"},
    $|  {"id":"e2","sourceNodeId":"review","targetNodeId":"next"},
    $|  {"id":"e3","sourceNodeId":"next","targetNodeId":"end"}
    $| ]}
  s
}

///|
fn i260_gateway_flow() -> String {
  let s =
    $|{"name":"i260-gateway","displayName":"260 网关穿透","type":"approval",
    $| "nodes":[
    $|  {"id":"start","type":"snaker:start"},
    $|  {"id":"apply","type":"snaker:task","properties":{"assignee":"applicant"}},
    $|  {"id":"review","type":"snaker:task","properties":{"assignee":"leader"}},
    $|  {"id":"route","type":"snaker:decision"},
    $|  {"id":"left","type":"snaker:task","properties":{"candidateUsers":"uLeft"}},
    $|  {"id":"right","type":"snaker:task","properties":{"candidateUsers":"uRight"}},
    $|  {"id":"end","type":"snaker:end"}
    $| ],
    $| "edges":[
    $|  {"id":"e0","sourceNodeId":"start","targetNodeId":"apply"},
    $|  {"id":"e1","sourceNodeId":"apply","targetNodeId":"review"},
    $|  {"id":"e2","sourceNodeId":"review","targetNodeId":"route"},
    $|  {"id":"e3","sourceNodeId":"route","targetNodeId":"left"},
    $|  {"id":"e4","sourceNodeId":"route","targetNodeId":"right"},
    $|  {"id":"e5","sourceNodeId":"left","targetNodeId":"end"},
    $|  {"id":"e6","sourceNodeId":"right","targetNodeId":"end"}
    $| ]}
  s
}

///|
let i260_org : @spi.OrgUserProviderFnsSync = {
  find_dept_leaders: dept => {
    match dept {
      "D1" => ["leader1", "shared"]
      "D2" => ["leader2", "shared"]
      "BAD" => raise @error.Business("bad dept")
      _ => []
    }
  },
  find_dept_main_leaders: dept => {
    match dept {
      "D1" => ["boss1"]
      "D2" => ["boss2"]
      _ => []
    }
  },
  find_by_role: role => {
    match role {
      "R1" => ["role1", "shared"]
      "R2" => ["role2", "shared"]
      "BAD" => raise @error.Business("bad role")
      _ => []
    }
  },
}

///|
let i260_post : @spi.PostUserProviderFnsSync = {
  find_by_post: code => {
    match code {
      "P1" => ["post1", "shared"]
      "P2" => ["post2", "shared"]
      "BAD" => raise @error.Business("bad post")
      _ => []
    }
  },
}

///|
fn i260_search(page_calls : Array[@model.PageQuery]) -> @spi.UserSearchProviderFnsSync {
  {
    page: fn(query) {
      page_calls.push(query)
      let row : Map[String, Json] = Map([])
      row["id"] = @json.string_of("all-user")
      row["realName"] = @json.string_of("全部用户")
      @model.PageResult::new(query.page_num(), query.page_size(), 1L, [row])
    },
    find_by_id: fn(uid) {
      let row : Map[String, Json] = Map([])
      row["id"] = @json.string_of(uid)
      row["userId"] = @json.string_of(uid)
      row["realName"] = @json.string_of("用户-\{uid}")
      row["deptName"] = @json.string_of("测试部")
      Some(row)
    },
  }
}

///|
async fn i260_setup(
  content : String,
  start_args : @json.FlowData,
  search : @spi.UserSearchProviderFnsSync?,
  org~ : @spi.OrgUserProviderFnsSync? = Some(i260_org),
  post~ : @spi.PostUserProviderFnsSync? = Some(i260_post),
) -> (
  @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository],
  @mem.MemoryRepository,
  Int64,
) raise {
  let repo = @mem.MemoryRepository::new()
  let ctx = @spi.Ctx::new(repo, repo)
  let gen = @id_gen.AtomicIdGenerator::new(1L)
  let mut configured = ctx.with_id_generator(fn() { gen.next_id() })
  match search {
    Some(provider) => configured = configured.with_user_search_provider_sync(provider)
    None => ()
  }
  match org {
    Some(provider) => configured = configured.with_org_user_provider_sync(provider)
    None => ()
  }
  match post {
    Some(provider) => configured = configured.with_post_user_provider_sync(provider)
    None => ()
  }
  let facade = @facade.Facade::make(configured)
  let define_info : @model.ProcessDefine = {
    id: 0L,
    name: "i260",
    display_name: "260 候选页",
    define_type: "approval",
    state: 1,
    content,
    version: 1,
    create_time: None,
    create_user: None,
    update_time: None,
    update_user: None,
  }
  repo.save_define(define_info)
  let entries = [("processDefineId", define_info.id.to_string()), ("operator", "applicant1")]
  if !start_args.is_empty() {
    entries.push(("f_task_01", start_args.get_str("f_task_01").unwrap_or("")))
  }
  let env = facade.flow("processInstance/startAndExecute", targs(entries))
  assert_eq(code_of(env), 0L)
  let iid = parse_iid(@json.get_str(data_of(env), "processInstanceId").unwrap_or("0"))
  (facade, repo, iid)
}

///|
async fn i260_candidate(
  facade : @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository],
  task_id : Int64,
  extra~ : Array[(String, String)] = [],
) -> Json raise {
  let entries = [("processTaskId", task_id.to_string())]
  for pair in extra {
    entries.push(pair)
  }
  facade.flow("processTask/candidatePage", targs(entries))
}

///|
fn i260_ids(data : Json) -> Array[String] {
  let out : Array[String] = []
  for row in rows_of(data) {
    out.push(@json.get_str(row, "id").unwrap_or(""))
  }
  out
}

///|
async test "i260: 未配置候选源仍回退用户搜索" {
  let calls : Array[@model.PageQuery] = []
  let (facade, repo, iid) = i260_setup(i260_flow("{}"), @json.FlowData::new(), Some(i260_search(calls)))
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  assert_eq(code_of(env), 0L)
  assert_eq(calls.length(), 1)
  assert_eq(i260_ids(data_of(env)), ["all-user"])
}

///|
async test "i260: 已配置但解析为空返回空页，不回退全量用户" {
  let calls : Array[@model.PageQuery] = []
  let (facade, repo, iid) = i260_setup(
    i260_flow("{\"candidateUsers\":\"\",\"candidateGroups\":\"missing\"}"),
    @json.FlowData::new(),
    Some(i260_search(calls)),
  )
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  let data = data_of(env)
  assert_eq(code_of(env), 0L)
  assert_eq(calls.length(), 0)
  assert_eq(rows_of(data).length(), 0)
  assert_eq(@json.get_i64(data, "recordCount").unwrap(), 0L)
  assert_eq(@json.get_i64(data, "totalPage").unwrap(), 0L)
}

///|
async test "i260: Global 用户+角色并集、稳定去重且保留行键" {
  let calls : Array[@model.PageQuery] = []
  let (facade, repo, iid) = i260_setup(
    i260_flow("{\"candidateUsers\":\"user1,user2\",\"candidateGroups\":\"R1,R2\"}"),
    @json.FlowData::new(),
    Some(i260_search(calls)),
  )
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  let data = data_of(env)
  assert_eq(calls.length(), 0)
  assert_eq(i260_ids(data), ["user1", "user2", "role1", "shared", "role2"])
  let first = rows_of(data)[0]
  assert_eq(@json.get_str(first, "realName").unwrap(), "用户-user1")
  assert_eq(@json.get_str(first, "deptName").unwrap(), "测试部")
}

///|
async test "i260: Post/Dept 指定处理类与默认 Global 多来源并集" {
  let calls : Array[@model.PageQuery] = []
  let properties =
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.PostCandidateHandler\"," +
    "\"candidatePosts\":[\"P1\",\"P2\",\"BAD\"],\"candidateUsers\":\"user1,shared\"}"
  let (facade, repo, iid) = i260_setup(i260_flow(properties), @json.FlowData::new(), Some(i260_search(calls)))
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  assert_eq(calls.length(), 0)
  assert_eq(i260_ids(data_of(env)), ["post1", "shared", "post2", "user1"])

  let dept_properties =
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.DeptLeaderCandidateHandler\"," +
    "\"candidateDeptIds\":\"D1,D2,BAD\",\"candidateUsers\":\"user1\"}"
  let (facade2, repo2, iid2) = i260_setup(i260_flow(dept_properties), @json.FlowData::new(), None)
  let tid2 = (doing_task_for(repo2, iid2, "leader")).task_id
  let env2 = i260_candidate(facade2, tid2)
  assert_eq(i260_ids(data_of(env2)), ["leader1", "shared", "leader2", "user1"])
}

///|
async test "i260: 单来源失败不影响其他来源，全部失败仍空页" {
  let calls : Array[@model.PageQuery] = []
  let properties =
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.PostCandidateHandler\"," +
    "\"candidatePosts\":\"BAD,P1\",\"candidateUsers\":\"user1\"}"
  let (facade, repo, iid) = i260_setup(i260_flow(properties), @json.FlowData::new(), Some(i260_search(calls)))
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  assert_eq(i260_ids(data_of(env)), ["post1", "shared", "user1"])
  assert_eq(calls.length(), 0)

  let all_bad = i260_flow(
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.PostCandidateHandler\"," +
    "\"candidatePosts\":\"BAD\"}",
  )
  let (facade2, repo2, iid2) = i260_setup(all_bad, @json.FlowData::new(), Some(i260_search(calls)))
  let tid2 = (doing_task_for(repo2, iid2, "leader")).task_id
  let env2 = i260_candidate(facade2, tid2)
  assert_eq(rows_of(data_of(env2)).length(), 0)
  assert_eq(calls.length(), 0)
}

///|
async test "i260: SameAsAssignee 忽略 tf_nextNodeOperator，FormField 请求参数覆盖实例变量" {
  let same = i260_flow(
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler\"," +
    "\"assignee\":\"applicant,leader\"}",
  )
  let (facade, repo, iid) = i260_setup(same, @json.FlowData::new(), None)
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid, extra=[("tf_nextNodeOperator", "wrong")])
  assert_eq(i260_ids(data_of(env)), ["applicant1", "leader"])

  let form = i260_flow(
    "{\"candidateHandler\":\"com.mldong.jeeflow.interceptor.impl.FormFieldCandidateHandler\"}",
  ).replace_all(old="\"next\"", new="\"task_01\"")
  let start_args = @json.FlowData::new()
  start_args.insert_str("f_task_01", "instanceUser")
  let (facade2, repo2, iid2) = i260_setup(form, start_args, None)
  let tid2 = (doing_task_for(repo2, iid2, "leader")).task_id
  let env2 = i260_candidate(facade2, tid2, extra=[("f_task_01", "requestUser")])
  assert_eq(i260_ids(data_of(env2)), ["requestUser"])
}

///|
async test "i260: 下一节点穿透 decision 网关并合并两侧候选" {
  let (facade, repo, iid) = i260_setup(i260_gateway_flow(), @json.FlowData::new(), None)
  let tid = (doing_task_for(repo, iid, "leader")).task_id
  let env = i260_candidate(facade, tid)
  assert_eq(i260_ids(data_of(env)), ["uLeft", "uRight"])
}
