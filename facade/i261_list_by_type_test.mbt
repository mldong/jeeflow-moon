// issues/261 · 门面 `processDesign/listByType` 只出「可发起」的流程。
//
// 旧形状（本文件之前该 action 在本栈**零用例**，形状只钉在 java 侧）：designPage 全量吐，
// 无启用定义的设计也吐、`processDefineId`/`processDefineState` 落 `null`；前端 apply-list 只有
// `processDefineState !== 0` 一道过滤，挡不住 `null` ⇒「卡片看得见、点进去 startAndExecute 必失败」。
// 另一处：最新一版被 `upAndDown` 禁用（state=0）但更早还有启用版时，旧形状取那条**禁用版**
// （先比版本、后看状态）并把卡片藏掉，而内置版引擎回落到更早的启用版。
//
// 权威基准：java 参考实现 `JeeflowFacade.java:1773-1823`（先 `state=1` 过滤、再比 `version`，
// 与内置版 `ProcessDefineMapper.selectLastByName` `where t.name=? and t.state=1 order by version desc limit 1`
// 同序）＋ `JeeflowFacadeTest.java:2644-2790` 三枚用例 ＋ spec `06-facade.md:1205-1232`。
// 四条契约：①每 name 取「state=1 的定义中 version 最大」那条；②无启用定义 ⇒ 整条 item 不产出
//（`null` 不再是这两个键的合法出口值）；③某 type 过滤后无 item ⇒ 该组 key 不出现；④其余出口
// 字段名/形状/组内行序/雪花 id 字符串化一律不变。组遍历序不作契约（spec 06「分组序契约」）。
//
// 复用同包 helper：targs / code_of / msg_of / data_of / ob_cell。

///|
fn i261_check(cond : Bool, label : String) -> Unit {
  if !cond {
    abort("[i261-listByType] 红样：" + label)
  }
}

///|
fn i261_facade(
  repo : @mem.MemoryRepository
) -> @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository] {
  let gen = @id_gen.AtomicIdGenerator::new(1L)
  let ctx = @spi.Ctx::new(repo, repo).with_id_generator(fn() { gen.next_id() })
  @facade.Facade::make(ctx)
}

///|
/// 最小可发布流程图（start→apply(applicant)→end）
fn i261_graph(name : String, display_name : String, type_ : String) -> Json {
  let g = @json.empty_object()
  @json.obj_set(g, "name", @json.string_of(name))
  @json.obj_set(g, "displayName", @json.string_of(display_name))
  @json.obj_set(g, "type", @json.string_of(type_))
  let nodes = @json.empty_array()
  for spec in [
    ("start", "snaker:start", "开始", ""),
    ("apply", "snaker:task", "申请", "applicant"),
    ("end", "snaker:end", "结束", ""),
  ] {
    let (id, ntype, text, assignee) = spec
    let n = @json.empty_object()
    @json.obj_set(n, "id", @json.string_of(id))
    @json.obj_set(n, "type", @json.string_of(ntype))
    let t = @json.empty_object()
    @json.obj_set(t, "value", @json.string_of(text))
    @json.obj_set(n, "text", t)
    if assignee != "" {
      let p = @json.empty_object()
      @json.obj_set(p, "assignee", @json.string_of(assignee))
      @json.obj_set(n, "properties", p)
    }
    @json.arr_push(nodes, n)
  }
  @json.obj_set(g, "nodes", nodes)
  let edges = @json.empty_array()
  for e in [("e1", "start", "apply"), ("e2", "apply", "end")] {
    let (eid, from, to) = e
    let edge = @json.empty_object()
    @json.obj_set(edge, "id", @json.string_of(eid))
    @json.obj_set(edge, "sourceNodeId", @json.string_of(from))
    @json.obj_set(edge, "targetNodeId", @json.string_of(to))
    @json.arr_push(edges, edge)
  }
  @json.obj_set(g, "edges", edges)
  g
}

///|
/// save + updateDefine ⇒ 设计 id（出口已字符串化）
async fn i261_design(
  facade : @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository],
  name : String, display_name : String, type_ : String,
) -> String {
  let senv = facade.flow(
    "processDesign/save",
    targs([("name", name), ("displayName", display_name), ("type", type_), ("operator", "user1")]),
  )
  i261_check(code_of(senv) == 0L, "processDesign/save code=0（msg=\{msg_of(senv)}）")
  let did = ob_cell(data_of(senv), "id")
  i261_check(did != "<missing>", "save 出口含 data.id（实得 <\{did}>）")
  let uargs = targs([("processDesignId", did), ("operator", "user1")])
  uargs["content"] = i261_graph(name, display_name, type_)
  let uenv = facade.flow("processDesign/updateDefine", uargs)
  i261_check(code_of(uenv) == 0L, "processDesign/updateDefine code=0（msg=\{msg_of(uenv)}）")
  did
}

///|
/// deploy 一次 ⇒ 该版定义 id（十进制串）
async fn i261_deploy(
  facade : @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository],
  design_id : String,
) -> String {
  let env = facade.flow("processDesign/deploy", targs([("id", design_id), ("operator", "user1")]))
  i261_check(code_of(env) == 0L, "processDesign/deploy code=0（msg=\{msg_of(env)}）")
  let did = ob_cell(data_of(env), "processDefineId")
  i261_check(did != "<missing>", "deploy 出口含 processDefineId（实得 <\{did}>）")
  did
}

///|
/// upAndDown opType=0 ⇒ 禁用该版定义
async fn i261_disable(
  facade : @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository],
  define_id : String,
) -> Unit {
  let env = facade.flow(
    "processDefine/upAndDown",
    targs([("id", define_id), ("opType", "0"), ("operator", "user1")]),
  )
  i261_check(code_of(env) == 0L, "processDefine/upAndDown 禁用 code=0（msg=\{msg_of(env)}）")
}

///|
async fn i261_groups(
  facade : @facade.Facade[@mem.MemoryRepository, @mem.MemoryRepository]
) -> Json {
  let env = facade.flow("processDesign/listByType", targs([]))
  i261_check(code_of(env) == 0L, "listByType code=0（msg=\{msg_of(env)}）")
  let data = data_of(env)
  i261_check(
    match data {
      Json::Object(_) => true
      _ => false
    },
    "data 必须是 type→items 的 map 形态",
  )
  data
}

///|
/// 出口分组 key
fn i261_keys(data : Json) -> Array[String] {
  let out : Array[String] = []
  match data {
    Json::Object(m) => for k, _v in m {
      out.push(k)
    }
    _ => ()
  }
  out
}

///|
fn i261_has_key(data : Json, key : String) -> Bool {
  let mut hit = false
  match data {
    Json::Object(m) => for k, _v in m {
      if k == key {
        hit = true
      }
    }
    _ => ()
  }
  hit
}

///|
/// 全出口拍成 `type=items` 文本（红样信息用）
fn i261_dump(data : Json) -> String {
  let b = StringBuilder()
  match data {
    Json::Object(m) => for k, v in m {
      b.write_string("\{k}=\{@json.stringify(v)} ")
    }
    _ => b.write_string("<非对象>")
  }
  b.to_string()
}

///|
fn i261_items(data : Json, key : String) -> Array[Json] {
  match @json.get(data, key) {
    Some(Json::Array(a)) => a
    _ => []
  }
}

///|
/// 跨组按 name 找 item
fn i261_find(data : Json, name : String) -> Json? {
  let mut hit : Json? = None
  match data {
    Json::Object(m) => for _k, v in m {
      match v {
        Json::Array(items) => for it in items {
          if @json.get_str(it, "name") == Some(name) {
            hit = Some(it)
          }
        }
        _ => ()
      }
    }
    _ => ()
  }
  hit
}

///|
/// item 的 processDefineId（缺失/为 null 一律给 "<missing>"）
fn i261_define_id(item : Json?) -> String {
  match item {
    Some(it) =>
      match @json.get_str(it, "processDefineId") {
        Some(s) => s
        None => "<missing>"
      }
    None => "<no-item>"
  }
}

///|
/// 全表不变式（issues/261 契约②③）：每条 item 的 processDefineId 非空串、processDefineState 恒 1；
/// 每个出现的组都非空。
fn i261_assert_only_startable(data : Json) -> Unit {
  match data {
    Json::Object(m) => for k, v in m {
      match v {
        Json::Array(items) => {
          i261_check(
            !items.is_empty(),
            "组 \{k} 过滤后为空 ⇒ 该 key 不该出现在出口（契约③）：\{i261_dump(data)}",
          )
          for it in items {
            let pid_ok = match @json.get_str(it, "processDefineId") {
              Some(s) => s != ""
              None => false
            }
            i261_check(
              pid_ok,
              "processDefineId 不允许 null/缺失（点进去 startAndExecute 必失败）：\{@json.stringify(it)}",
            )
            i261_check(
              @json.get_i64(it, "processDefineState") == Some(1L),
              "processDefineState 恒为 1（0 与 null 都不是合法出口值）：\{@json.stringify(it)}",
            )
          }
        }
        other => i261_check(false, "组 \{k} 的值不是数组：\{@json.stringify(other)}")
      }
    }
    _ => i261_check(false, "data 不是 map：\{i261_dump(data)}")
  }
}

///|
/// 回归（契约④）：已发布设计出组出项，出口八键与形状不变（issues/28 ＋ java testDesignListByType）
async test "i261-回归 deploy 后的设计按 type 出组、八键形状不变" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let d1 = i261_design(facade, "i261leave", "请假", "i261approval")
  let def1 = i261_deploy(facade, d1)
  let d2 = i261_design(facade, "i261pay", "报销", "i261finance")
  let _def2 = i261_deploy(facade, d2)
  let groups = i261_groups(facade)
  i261_check(i261_has_key(groups, "i261approval"), "分组含 i261approval：\{i261_dump(groups)}")
  i261_check(i261_has_key(groups, "i261finance"), "分组含 i261finance：\{i261_dump(groups)}")
  let items = i261_items(groups, "i261approval")
  i261_check(items.length() == 1, "i261approval 组内一条（实得 \{items.length()}）")
  let item = items[0]
  i261_check(@json.get_str(item, "name") == Some("i261leave"), "name＝i261leave")
  i261_check(@json.get_str(item, "displayName") == Some("请假"), "displayName＝请假")
  i261_check(
    @json.get_str(item, "processDesignId") == Some(d1),
    "processDesignId＝设计 id（实得 <\{ob_cell(item, "processDesignId")}>）",
  )
  i261_check(
    @json.get_str(item, "processDefineId") == Some(def1),
    "processDefineId＝启用定义 id（实得 <\{ob_cell(item, "processDefineId")}>）",
  )
  i261_check(
    @json.get_i64(item, "processDefineState") == Some(1L),
    "processDefineState＝1（实得 <\{ob_cell(item, "processDefineState")}>）",
  )
  // 雪花 id 出口仍是字符串（形状维持现状）
  i261_check(
    match @json.get(item, "processDefineId") {
      Some(Json::String(_)) => true
      _ => false
    },
    "processDefineId 仍是字符串出口",
  )
  // 其余键位保留（icon/remark 未设 ⇒ 仍出键、值为 null）
  for k in ["processDesignId", "name", "displayName", "icon", "remark", "jsonObject"] {
    i261_check(@json.get(item, k) is Some(_), "出口含键 \{k}")
  }
  // jsonObject＝最新设计稿（设计器回显）
  let job = @json.get(item, "jsonObject").unwrap_or(@json.null_json())
  i261_check(@json.get_str(job, "name") == Some("i261leave"), "jsonObject 回显设计稿 name")
  i261_check(
    match @json.get(job, "nodes") {
      Some(Json::Array(a)) => a.length() == 3
      _ => false
    },
    "jsonObject 含三节点",
  )
  i261_assert_only_startable(groups)
}

///|
/// 契约①：只有设计稿、从未 deploy ⇒ item 不出现，且它的 type 组也不出现
async test "i261-① 从未发布的设计不出现在出口，其 type 组也不出现" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let _d = i261_design(facade, "i261undeployed", "未发布", "i261none")
  // 同批放一条已发布的，证明「出口本身是通的」，不是整体空表
  let d2 = i261_design(facade, "i261ok", "已发布", "i261oktype")
  let _ = i261_deploy(facade, d2)
  let groups = i261_groups(facade)
  i261_check(
    i261_find(groups, "i261undeployed") is None,
    "未发布设计不得出现在出口（旧形状在这里出 item 且 processDefineId=null）：\{i261_dump(groups)}",
  )
  i261_check(
    !i261_has_key(groups, "i261none"),
    "未发布设计的 type 组不应出现（契约③）：\{i261_dump(groups)}",
  )
  i261_check(i261_has_key(groups, "i261oktype"), "已发布设计的组照常出现")
  i261_assert_only_startable(groups)
}

///|
/// issues/81 改判：唯一一版被 upAndDown 禁用 ⇒ 该设计整条不出现。
/// 旧期望（本仓此前无该 action 用例，形状钉在 java 侧 testDesignListByTypeProcessDefineState）是
/// 「item 仍出现，且 processDefineState=0 让前端置灰」——前端 `!== 0` 挡不住 null，故统一下沉引擎出口。
async test "i261-改判 唯一版禁用后该设计不再出现，其 type 组也不出现" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let d = i261_design(facade, "i261single", "唯一版禁用", "i261singletype")
  let def = i261_deploy(facade, d)
  // 启用档先验一次「出现」，再禁用，证明红绿差是这次禁用造成的
  let before = i261_groups(facade)
  i261_check(
    i261_define_id(i261_find(before, "i261single")) == def,
    "禁用前该设计在出口且指向那条启用定义：\{i261_dump(before)}",
  )
  i261_disable(facade, def)
  let after = i261_groups(facade)
  i261_check(
    i261_find(after, "i261single") is None,
    "定义禁用后 i261single 不应再出现在 listByType 出口（旧形状＝出现且 state=0）：\{i261_dump(after)}",
  )
  i261_check(
    !i261_has_key(after, "i261singletype"),
    "唯一版禁用的 type 组不应出现（契约③）：\{i261_dump(after)}",
  )
  i261_assert_only_startable(after)
}

///|
/// 契约②：最新一版禁用、更早还有启用版 ⇒ 回落到那条更早的启用版（内置版 selectLastByName 同序），
/// 不是把卡片藏掉
async test "i261-② 禁用最新版回落到更早的启用版" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let d = i261_design(facade, "i261fall", "回落", "i261falltype")
  let v1 = i261_deploy(facade, d)
  let v2 = i261_deploy(facade, d)
  i261_check(v1 != v2, "两次 deploy 应生成两条定义（实得 v1=\{v1} v2=\{v2}）")
  i261_disable(facade, v2)
  let groups = i261_groups(facade)
  let items = i261_items(groups, "i261falltype")
  i261_check(items.length() == 1, "回落分组只有一条（实得 \{items.length()}）：\{i261_dump(groups)}")
  let item = items[0]
  i261_check(
    i261_define_id(Some(item)) == v1,
    "最新禁用时应回落到更早的启用版 v1=\{v1}（旧形状先比版本 ⇒ 给禁用版 v2=\{v2} 并把卡片藏掉）",
  )
  i261_check(
    @json.get_i64(item, "processDefineState") == Some(1L),
    "回落项 processDefineState＝1（实得 <\{ob_cell(item, "processDefineState")}>）",
  )
  i261_assert_only_startable(groups)
}

///|
/// 契约②③全表不变式：混合夹具（未发布／唯一版禁用／最新禁用回落／正常启用）之后，
/// 出口每条 item 都可发起、且无空组
async test "i261-③ 全表不变式：出口每条 item 都可发起、无空组" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let _a = i261_design(facade, "i261xundeploy", "混合-未发布", "i261xnone")
  let b = i261_design(facade, "i261xoff", "混合-唯一禁用", "i261xoff")
  let b_def = i261_deploy(facade, b)
  i261_disable(facade, b_def)
  let c = i261_design(facade, "i261xfall", "混合-回落", "i261xfall")
  let c_v1 = i261_deploy(facade, c)
  let c_v2 = i261_deploy(facade, c)
  i261_disable(facade, c_v2)
  // 与回落同 type 的另一条正常启用项：证明组不会因过滤被误删
  let e = i261_design(facade, "i261xok", "混合-启用", "i261xfall")
  let e_def = i261_deploy(facade, e)
  let groups = i261_groups(facade)
  i261_assert_only_startable(groups)
  i261_check(
    !i261_has_key(groups, "i261xnone") && !i261_has_key(groups, "i261xoff"),
    "无启用定义的 type 组不出现在出口：\{i261_dump(groups)}",
  )
  i261_check(
    i261_find(groups, "i261xundeploy") is None && i261_find(groups, "i261xoff") is None,
    "未发布／唯一禁用两条都不出项：\{i261_dump(groups)}",
  )
  let fall = i261_items(groups, "i261xfall")
  i261_check(fall.length() == 2, "i261xfall 组两条（实得 \{fall.length()}）：\{i261_dump(groups)}")
  i261_check(
    i261_define_id(i261_find(groups, "i261xfall")) == c_v1,
    "回落项指向 v1=\{c_v1}（实得 <\{i261_define_id(i261_find(groups, "i261xfall"))}>）",
  )
  i261_check(
    i261_define_id(i261_find(groups, "i261xok")) == e_def,
    "正常项指向自己的启用定义 e_def=\{e_def}",
  )
}

///|
/// 边界：全库无可发起定义 ⇒ 出口空 map（不是空组、也不是带 null 的项）
async test "i261-边界 全库无可发起定义时出口是空 map" {
  let facade = i261_facade(@mem.MemoryRepository::new())
  let _d = i261_design(facade, "i261only", "只有设计稿", "i261onlytype")
  let groups = i261_groups(facade)
  i261_check(i261_keys(groups).is_empty(), "出口应为空 map（实得 \{i261_dump(groups)}）")
  i261_check(i261_find(groups, "i261only") is None, "未发布设计不出现：\{i261_dump(groups)}")
  i261_assert_only_startable(groups)
}
