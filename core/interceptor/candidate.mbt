// issues/260：六枚内置 CandidateHandler + 上下文重载适配 + 候选源并集。
// MoonBit 无反射，运行时按 Java FQCN 显式注册；旧单参签名经适配器默认回退。

///|
/// CandidateHandler 的 MoonBit 闭包形态。`handle` 保留旧签名；`handle_with_context`
/// 是两参重载，未重载时由 `make` 自动委托旧实现。
pub(all) struct CandidateHandler {
  handle : (async (@parser.NodeModel) -> Array[String] raise @error.JeeflowError)
  handle_with_context : (async (@parser.NodeModel, @exec.Execution) -> Array[String] raise @error.JeeflowError)
}

///|
/// 旧签名构造：上下文重载默认调用旧实现（对齐 Java default 方法）。
pub fn CandidateHandler::make(
  handle : (async (@parser.NodeModel) -> Array[String] raise @error.JeeflowError)
) -> CandidateHandler {
  {
    handle,
    handle_with_context: async fn(node, _execution) raise @error.JeeflowError { handle(node) },
  }
}

///|
/// 上下文重载构造：旧签名保留空结果，运行时统一走两参入口。
pub fn CandidateHandler::with_context(
  handle_with_context : (async (@parser.NodeModel, @exec.Execution) -> Array[String] raise @error.JeeflowError)
) -> CandidateHandler {
  {
    handle: async fn(_node) raise @error.JeeflowError { [] },
    handle_with_context,
  }
}

///|
pub async fn CandidateHandler::run(
  self : CandidateHandler,
  node : @parser.NodeModel,
  execution : @exec.Execution
) -> Array[String] raise @error.JeeflowError {
  (self.handle_with_context)(node, execution)
}

///|
/// 用户 ID 统一归一：trim、丢空、保序去重；"0" 与数字 0 均是合法值。
pub fn normalize_user_ids(raw : Array[String]) -> Array[String] {
  @model.normalize_actors(raw)
}

///|
/// 候选值解析：字符串按英文逗号拆；数组逐元素读取且不二次拆逗号；标量原样读取。
pub fn split_values(value : Json?) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Unit] = Map([])
  match value {
    None => ()
    Some(v) =>
      match @json.as_array(v) {
        Some(items) =>
          for item in items {
            append_unique_trimmed_id(out, seen, json_scalar_to_string(item))
          }
        None =>
          for part in comma_tokens(json_scalar_to_string(v)) {
            append_unique_trimmed_id(out, seen, part)
          }
      }
  }
  out
}

///|
/// FormField 四档查找：f_<nodeKey> → 裸名 → # 右段裸名/f_ → _NN base 的 f_/裸名。
/// 键存在即命中，JSON null 也命中，随后折成空列表。
pub fn find_field_value(args : @json.FlowData, node_key : String) -> Json? {
  find_form_user_field_value(args, node_key)
}

///|
/// 是否配置了候选源。用于 candidatePage 区分「未配置」与「配置后为空」。
pub fn has_candidate_source(node : @parser.NodeModel) -> Bool {
  if !split_values(node.candidate_prop("candidateUsers")).is_empty() ||
    !split_values(node.candidate_prop("candidateGroups")).is_empty() ||
    nonblank(node.candidate_handler()) {
    return true
  }
  if !split_values(node.candidate_posts()).is_empty() ||
    !split_values(node.candidate_dept_ids()).is_empty() {
    return true
  }
  match node.candidate_handler() {
    Some(handler) =>
      handler.trim(chars=" \t\r\n").has_suffix("SameAsAssigneeCandidateHandler") &&
      (nonblank(node.assignee()) || nonblank(node.assignment_handler()))
    None => false
  }
}

///|
fn nonblank(value : String?) -> Bool {
  match value {
    Some(v) => !v.trim(chars=" \t\r\n").is_empty()
    None => false
  }
}

///|
/// 1. GlobalCandidateHandler —— candidateUsers + candidateGroups 稳定并集。
pub fn global_candidate_handler(
  org : @spi.OrgUserProviderFns?
) -> CandidateHandler {
  CandidateHandler::make(async fn(node) raise @error.JeeflowError {
    let out = normalize_user_ids(split_values(node.candidate_prop("candidateUsers")))
    match org {
      None => out
      Some(provider) => {
        for role in split_values(node.candidate_prop("candidateGroups")) {
          let users = try {
            (provider.find_by_role)(role)
          } catch {
            _ => []
          }
          for user_id in users {
            out.push(user_id)
          }
        }
        normalize_user_ids(out)
      }
    }
  })
}

///|
/// 2. PostCandidateHandler —— 多岗位编码逐个查询，单条异常只跳过该岗位。
pub fn post_candidate_handler(
  post : @spi.PostUserProviderFns?
) -> CandidateHandler {
  CandidateHandler::make(async fn(node) raise @error.JeeflowError {
    match post {
      None => []
      Some(provider) => {
        let out : Array[String] = []
        for code in split_values(node.candidate_posts()) {
          let users = try {
            (provider.find_by_post)(code)
          } catch {
            _ => []
          }
          for user_id in users {
            out.push(user_id)
          }
        }
        normalize_user_ids(out)
      }
    }
  })
}

///|
/// 3/4. 部门负责人／分管领导候选，公共解析只切换 OrgUserProvider 的方法。
pub fn dept_candidate_handler(
  org : @spi.OrgUserProviderFns?,
  main~ : Bool = false
) -> CandidateHandler {
  let need_main = main
  CandidateHandler::make(async fn(node) raise @error.JeeflowError {
    match org {
      None => []
      Some(provider) => {
        let out : Array[String] = []
        for dept_id in split_values(node.candidate_dept_ids()) {
          let users = try {
            if need_main {
              (provider.find_dept_main_leaders)(dept_id)
            } else {
              (provider.find_dept_leaders)(dept_id)
            }
          } catch {
            _ => []
          }
          for user_id in users {
            out.push(user_id)
          }
        }
        normalize_user_ids(out)
      }
    }
  })
}

///|
pub fn dept_leader_candidate_handler(
  org : @spi.OrgUserProviderFns?
) -> CandidateHandler {
  dept_candidate_handler(org)
}

///|
pub fn dept_main_leader_candidate_handler(
  org : @spi.OrgUserProviderFns?
) -> CandidateHandler {
  dept_candidate_handler(org, main=true)
}

///|
/// 5. SameAsAssigneeCandidateHandler —— 只走默认参与人解析，不读 tf_nextNodeOperator。
pub fn[R, E] same_as_assignee_candidate_handler(
  ctx : @spi.Ctx[R, E]
) -> CandidateHandler {
  CandidateHandler::with_context(async fn(node, execution) raise @error.JeeflowError {
    let previous = execution.current_node
    execution.current_node = Some(node)
    let actors = try {
      resolve_default_actors(ctx, node, execution)
    } catch {
      _ => []
    }
    execution.current_node = previous
    actors
  })
}

///|
/// 6. FormFieldCandidateHandler —— 按目标节点编码从执行变量取用户 ID。
pub fn form_field_candidate_handler() -> CandidateHandler {
  CandidateHandler::with_context(async fn(node, execution) raise @error.JeeflowError {
    normalize_user_ids(split_values(find_field_value(execution.args, node.id)))
  })
}

///|
/// 默认参与者解析纯函数，任务创建与 SameAsAssignee 共用：
/// assignee 字面量/变量/applicant 优先，为空才走 assignmentHandler；不含 nextNodeOperator。
pub async fn[R, E] resolve_default_actors(
  ctx : @spi.Ctx[R, E],
  node : @parser.NodeModel,
  execution : @exec.Execution
) -> Array[String] raise @error.JeeflowError {
  let out : Array[String] = []
  match node.assignee() {
    Some(assignee) =>
      if !assignee.is_empty() {
        for raw in assignee.split(",") {
          let mut token = raw.trim(chars=" \t\r\n").to_owned()
          if token.is_empty() {
            continue
          }
          if token.contains("applicant") {
            token = token.replace_all(old="applicant", new=execution.process_instance.operator)
          }
          match execution.args.get(token) {
            Some(Json::Array(items)) =>
              for item in items {
                append_unique_trimmed_id(out, Map([]), json_scalar_to_string(item))
              }
            Some(Json::Null) => append_unique_trimmed_id(out, Map([]), token)
            Some(value) => append_unique_trimmed_id(out, Map([]), json_scalar_to_string(value))
            None => append_unique_trimmed_id(out, Map([]), token)
          }
        }
      }
    None => ()
  }
  if !out.is_empty() {
    return normalize_user_ids(out)
  }
  match node.assignment_handler() {
    Some(name) =>
      match ctx.find_assignment_handler(name.trim(chars=" \t\r\n").to_owned()) {
        Some(handler) =>
          try {
            normalize_user_ids(@model.normalize_comma_actors((handler)(execution)))
          } catch {
            _ => []
          }
        None => []
      }
    None => []
  }
}

///|
/// 节点候选并集：指定 candidateHandler → 默认 Global（用户+角色）→ 稳定去重。
/// 指定处理类失败不阻断默认来源；未注册处理类按空结果处理。
pub async fn[R, E] resolve_candidates(
  ctx : @spi.Ctx[R, E],
  node : @parser.NodeModel,
  execution : @exec.Execution
) -> Array[String] raise @error.JeeflowError {
  let out : Array[String] = []
  let previous = execution.current_node
  execution.current_node = Some(node)
  match node.candidate_handler() {
    Some(name) => {
      let key = name.trim(chars=" \t\r\n").to_owned()
      if !key.is_empty() {
        match ctx.find_candidate_handler(key) {
          Some(handler) => {
            let users = try {
              (handler)(node, execution)
            } catch {
              _ => []
            }
            for user_id in users {
              out.push(user_id)
            }
          }
          None => ()
        }
      }
    }
    None => ()
  }
  execution.current_node = previous
  let default_global = try {
    (global_candidate_handler(ctx.org_user_provider).handle)(node)
  } catch {
    _ => []
  }
  for user_id in default_global {
    out.push(user_id)
  }
  normalize_user_ids(out)
}

///|
/// 六枚内置候选处理类按 Java FQCN 注册；即使 Provider 缺失也保留实体，避免元数据有、运行时无。
pub fn[R, E] register_builtin_candidate_handlers(ctx : @spi.Ctx[R, E]) -> Unit {
  let org = ctx.org_user_provider
  let post = ctx.post_user_provider
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.GlobalCandidateHandler",
    global_candidate_handler(org).handle_with_context,
  )
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.PostCandidateHandler",
    post_candidate_handler(post).handle_with_context,
  )
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.DeptLeaderCandidateHandler",
    dept_leader_candidate_handler(org).handle_with_context,
  )
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.DeptMainLeaderCandidateHandler",
    dept_main_leader_candidate_handler(org).handle_with_context,
  )
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.SameAsAssigneeCandidateHandler",
    same_as_assignee_candidate_handler(ctx).handle_with_context,
  )
  ctx.register_candidate_handler(
    "com.mldong.jeeflow.interceptor.impl.FormFieldCandidateHandler",
    form_field_candidate_handler().handle_with_context,
  )
}
