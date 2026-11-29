// issues/260：六枚候选处理类、旧签名适配、四档表单查找、元数据/运行时一致性。

///|
let ch_org : @spi.OrgUserProviderFnsSync = {
  find_dept_leaders: dept => {
    match dept {
      "D1" => ["leader1", "leader2"]
      "D2" => ["leader2", "leader3"]
      "BAD" => raise @error.Business("bad dept")
      _ => []
    }
  },
  find_dept_main_leaders: dept => {
    match dept {
      "D1" => ["boss1", "boss2"]
      "D2" => ["boss2", "boss3"]
      "BAD" => raise @error.Business("bad dept")
      _ => []
    }
  },
  find_by_role: role => {
    match role {
      "R1" => ["role1", "role2"]
      "R2" => ["role2", "role3"]
      "BAD" => raise @error.Business("bad role")
      _ => []
    }
  },
}

///|
let ch_post : @spi.PostUserProviderFnsSync = {
  find_by_post: code => {
    match code {
      "P1" => ["post1", "post2"]
      "P2" => ["post2", "post3"]
      "BAD" => raise @error.Business("bad post")
      "0" => ["zeroPostUser"]
      _ => []
    }
  },
}

///|
fn ch_node(id : String, pairs : Array[(String, Json)]) -> @parser.NodeModel {
  let properties : Map[String, Json] = Map([])
  for (key, value) in pairs {
    properties[key] = value
  }
  { id, node_type: @parser.Task, display_name: id, properties }
}

///|
fn ch_exec(
  node : @parser.NodeModel,
  args : @json.FlowData,
) -> @exec.Execution {
  let define_info : @model.ProcessDefine = {
    id: 1L,
    name: "candidate",
    display_name: "Candidate",
    define_type: "approval",
    state: 1,
    content: "{}",
    version: 1,
    create_time: None,
    create_user: None,
    update_time: None,
    update_user: None,
  }
  let instance = @model.ProcessInstance::create(define_info, "applicant1", args)
  let model : @parser.ProcessModel = {
    name: "candidate",
    display_name: "Candidate",
    model_type: "approval",
    expire_time: None,
    persist_mode: None,
    pre_interceptors: None,
    post_interceptors: None,
    rel_table_name: None,
    nodes: [node],
    edges: [],
  }
  let execution = @exec.Execution::make(instance, model, define_info, "operator1", args)
  execution.current_node = Some(node)
  execution
}

///|
async fn ch_run(
  handler : @interceptor.CandidateHandler,
  node : @parser.NodeModel,
  args : @json.FlowData,
) -> Array[String] raise @error.JeeflowError {
  handler.run(node, ch_exec(node, args))
}

///|
async test "ch: split_values 字符串/数组/标量/0/去重，数组元素不二次拆逗号" {
  assert_eq(
    @interceptor.split_values(Some(@json.string_of(" u1, ,u2,u1,0 "))),
    ["u1", "u2", "0"],
  )
  assert_eq(
    @interceptor.split_values(Some(@json.array_of([
      @json.string_of("u1,u2"),
      @json.string_of(" u2 "),
      @json.number_of(0L),
      @json.null_json(),
    ]))),
    ["u1,u2", "u2", "0"],
  )
  assert_eq(@interceptor.split_values(Some(@json.number_of(0L))), ["0"])
  assert_eq(@interceptor.split_values(Some(@json.null_json())), [])
  assert_eq(@interceptor.split_values(Some(@json.empty_object())), [])
}

///|
async test "ch: Global 默认用户+角色并集，单角色异常隔离，缺 Provider 只留用户" {
  let node = ch_node("review", [
    ("candidateUsers", @json.string_of("user1,user2")),
    ("candidateGroups", @json.string_of("R1,R2,BAD")),
  ])
  assert_eq(
    ch_run(@interceptor.global_candidate_handler(Some(ch_org.to_async())), node, @json.FlowData::new()),
    ["user1", "user2", "role1", "role2", "role3"],
  )
  assert_eq(
    ch_run(@interceptor.global_candidate_handler(None), node, @json.FlowData::new()),
    ["user1", "user2"],
  )
}

///|
async test "ch: Global 读取用户与角色数组，空数组不算配置" {
  let node = ch_node("review", [
    ("candidateUsers", @json.array_of([@json.string_of("user1"), @json.string_of("user2")])),
    ("candidateGroups", @json.array_of([@json.string_of("R1"), @json.string_of("R2")])),
  ])
  assert_true(@interceptor.has_candidate_source(node))
  assert_eq(
    ch_run(@interceptor.global_candidate_handler(Some(ch_org.to_async())), node, @json.FlowData::new()),
    ["user1", "user2", "role1", "role2", "role3"],
  )
  let empty = ch_node("review", [
    ("candidateUsers", @json.empty_array()),
    ("candidateGroups", @json.empty_array()),
  ])
  assert_false(@interceptor.has_candidate_source(empty))
}

///|
async test "ch: Post 多岗位保序合并、重复岗位只查一次、单岗位异常跳过" {
  let calls : Array[String] = []
  let provider : @spi.PostUserProviderFnsSync = {
    find_by_post: code => {
      calls.push(code)
      (ch_post.find_by_post)(code)
    },
  }
  let node = ch_node("review", [
    ("candidatePosts", @json.string_of("P1,P2,P1,BAD,0")),
  ])
  assert_eq(
    ch_run(@interceptor.post_candidate_handler(Some(provider.to_async())), node, @json.FlowData::new()),
    ["post1", "post2", "post3", "zeroPostUser"],
  )
  assert_eq(calls, ["P1", "P2", "BAD", "0"])
  assert_eq(
    ch_run(@interceptor.post_candidate_handler(None), node, @json.FlowData::new()),
    [],
  )
}

///|
async test "ch: 部门负责人/分管领导两档、多值与异常隔离" {
  let node = ch_node("review", [
    ("candidateDeptIds", @json.array_of([
      @json.string_of("D1"),
      @json.string_of("D2"),
      @json.string_of("BAD"),
      @json.string_of("D1"),
    ])),
  ])
  let args = @json.FlowData::new()
  assert_eq(
    ch_run(@interceptor.dept_leader_candidate_handler(Some(ch_org.to_async())), node, args),
    ["leader1", "leader2", "leader3"],
  )
  assert_eq(
    ch_run(@interceptor.dept_main_leader_candidate_handler(Some(ch_org.to_async())), node, args),
    ["boss1", "boss2", "boss3"],
  )
  assert_eq(
    ch_run(@interceptor.dept_leader_candidate_handler(None), node, args),
    [],
  )
}

///|
async test "ch: FormField 四档优先级、null 命中即停、数组元素不二次拆逗号" {
  let handler = @interceptor.form_field_candidate_handler()
  let node = ch_node("task_01", [])
  let args = @json.FlowData::new()
  args.insert_str("f_task_01", "u1,u2")
  args.insert_str("task_01", "wrong")
  args.insert_str("f_task", "wrong2")
  args.insert_str("task", "wrong3")
  assert_eq(ch_run(handler, node, args), ["u1", "u2"])

  let hash_node = ch_node("dept#approver", [])
  let hash_args = @json.FlowData::new()
  hash_args.insert_str("approver", "u3")
  hash_args.insert_str("f_approver", "wrong")
  assert_eq(ch_run(handler, hash_node, hash_args), ["u3"])

  let null_args = @json.FlowData::new()
  null_args.insert("f_task_01", @json.null_json())
  null_args.insert_str("task_01", "wrong")
  assert_eq(ch_run(handler, node, null_args), [])

  let array_args = @json.FlowData::new()
  array_args.insert("f_task_01", @json.array_of([
    @json.string_of("u1,u2"),
    @json.string_of("u3"),
    @json.string_of("u3"),
    @json.number_of(0L),
  ]))
  assert_eq(ch_run(handler, node, array_args), ["u1,u2", "u3", "0"])
  assert_eq((handler.handle)(node).is_empty(), true)
}

///|
async test "ch: SameAsAssignee 复用默认解析且忽略 tf_nextNodeOperator" {
  let ctx : @spi.Ctx[Int, Int] = @spi.Ctx::new(1, 2)
  ctx.register_assignment_handler(
    "com.mldong.jeeflow.interceptor.impl.OperatorAssignmentHandler",
    @interceptor.operator_assignment_handler(),
  )
  let handler = @interceptor.same_as_assignee_candidate_handler(ctx)
  let fixed = ch_node("review", [("assignee", @json.string_of("applicant,leader"))])
  let args = @json.FlowData::new()
  args.insert_str("tf_nextNodeOperator", "wrong")
  assert_eq(ch_run(handler, fixed, args), ["applicant1", "leader"])

  let variable = ch_node("review", [("assignee", @json.string_of("leaders"))])
  let var_args = @json.FlowData::new()
  var_args.insert("leaders", @json.array_of([@json.string_of("u1"), @json.string_of("u2")]))
  assert_eq(ch_run(handler, variable, var_args), ["u1", "u2"])

  let dynamic = ch_node("review", [
    ("assignmentHandler", @json.string_of("com.mldong.jeeflow.interceptor.impl.OperatorAssignmentHandler")),
  ])
  assert_eq(ch_run(handler, dynamic, @json.FlowData::new()), ["applicant1"])
  assert_eq(ch_run(handler, ch_node("review", []), @json.FlowData::new()), [])
  assert_eq((handler.handle)(fixed).is_empty(), true)
}

///|
async test "ch: 旧单参签名适配 + 指定处理类与默认 Global 并集" {
  let ctx : @spi.Ctx[Int, Int] = @spi.Ctx::new(1, 2)
    .with_org_user_provider_sync(ch_org)
  ctx.register_candidate_handler_legacy(
    "custom.LegacyCandidateHandler",
    async fn(node) raise @error.JeeflowError {
      @interceptor.split_values(node.candidate_posts())
    },
  )
  let node = ch_node("review", [
    ("candidateHandler", @json.string_of("custom.LegacyCandidateHandler")),
    ("candidatePosts", @json.string_of("P1,P2")),
    ("candidateUsers", @json.string_of("user1,post1")),
    ("candidateGroups", @json.string_of("R1")),
  ])
  assert_eq(
    @interceptor.resolve_candidates(ctx, node, ch_exec(node, @json.FlowData::new())),
    ["P1", "P2", "user1", "post1", "role1", "role2"],
  )
}

///|
test "ch: 候选源判定区分未配置、空值与配置后为空" {
  let empty = ch_node("review", [])
  assert_false(@interceptor.has_candidate_source(empty))
  let blank = ch_node("review", [
    ("candidatePosts", @json.empty_array()),
    ("candidateDeptIds", @json.string_of(" , ")),
  ])
  assert_false(@interceptor.has_candidate_source(blank))
  let missing = ch_node("review", [("candidatePosts", @json.string_of("missing"))])
  assert_true(@interceptor.has_candidate_source(missing))
  let zero = ch_node("review", [("candidateDeptIds", @json.number_of(0L))])
  assert_true(@interceptor.has_candidate_source(zero))
  let same = ch_node("review", [
    ("candidateHandler", @json.string_of("com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler")),
    ("assignee", @json.string_of("leader")),
  ])
  assert_true(@interceptor.has_candidate_source(same))
}

///|
async test "ch: 元数据六枚 Java FQCN/order/display 与运行时逐项可执行" {
  let expected = [
    ("com.mldong.jeeflow.interceptor.impl.GlobalCandidateHandler", "指定用户和角色候选人", -9999),
    ("com.mldong.jeeflow.interceptor.impl.PostCandidateHandler", "指定岗位候选人", 120),
    ("com.mldong.jeeflow.interceptor.impl.DeptLeaderCandidateHandler", "指定部门负责人候选人", 130),
    ("com.mldong.jeeflow.interceptor.impl.DeptMainLeaderCandidateHandler", "指定部门分管领导候选人", 140),
    ("com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler", "与下一节点办理人一致候选人", 150),
    ("com.mldong.jeeflow.interceptor.impl.FormFieldCandidateHandler", "表单字段候选人", 160),
  ]
  let ctx : @spi.Ctx[Int, Int] = @spi.Ctx::new(1, 2)
    .with_org_user_provider_sync(ch_org)
    .with_post_user_provider_sync(ch_post)
  ctx.register_assignment_handler(
    "com.mldong.jeeflow.interceptor.impl.OperatorAssignmentHandler",
    @interceptor.operator_assignment_handler(),
  )
  @interceptor.register_builtin_candidate_handlers(ctx)
  let metas = @metadata.HandlerRegistry::new().list_handlers("CandidateHandler")
  assert_eq(metas.length(), 6)
  let node = ch_node("review", [
    ("assignee", @json.string_of("applicant")),
    ("candidateUsers", @json.string_of("globalUser")),
    ("candidateGroups", @json.string_of("R1")),
    ("candidatePosts", @json.string_of("P1")),
    ("candidateDeptIds", @json.string_of("D1")),
  ])
  let args = @json.FlowData::new()
  args.insert_str("f_review", "formUser")
  for i, meta in metas {
    let (name, label, order) = expected[i]
    assert_eq(meta.class_name(), name)
    assert_eq(meta.display_name(), label)
    assert_eq(meta.order(), order)
    assert_eq(meta.group(), "built-in")
    let handler = ctx.find_candidate_handler(name).unwrap()
    let result = handler(node, ch_exec(node, args))
    assert_false(result.is_empty())
  }
}
