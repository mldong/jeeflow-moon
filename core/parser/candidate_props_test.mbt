// issues/260：候选节点属性读取与下一任务节点穿透。

///|
test "ch-parser: 候选属性顶层优先、field 兜底并保留数组原形" {
  let content =
    $|{"name":"props","nodes":[
    $| {"id":"start","type":"snaker:start"},
    $| {"id":"task","type":"snaker:task","properties":{
    $|  "candidateHandler":"com.mldong.jeeflow.interceptor.impl.PostCandidateHandler",
    $|  "candidatePosts":["P1","P2"],
    $|  "field":{"candidateUsers":"u1,u2","candidateDeptIds":"D1,D2"}
    $| }},
    $| {"id":"end","type":"snaker:end"}
    $| ]}
  let model = @parser.parse_model(content)
  let task = model.get_node("task").unwrap()
  assert_eq(task.candidate_handler().unwrap(), "com.mldong.jeeflow.interceptor.impl.PostCandidateHandler")
  assert_eq(task.candidate_users().unwrap(), "u1,u2")
  assert_eq(@json.as_str(task.candidate_dept_ids().unwrap()).unwrap(), "D1,D2")
  assert_eq(task.candidate_posts().unwrap().stringify(), "[\"P1\",\"P2\"]")
}

///|
test "ch-parser: get_next_task_models 直连优先、无直连时穿透网关且防环" {
  let content =
    $|{"name":"next","nodes":[
    $| {"id":"a","type":"snaker:task"},
    $| {"id":"route","type":"snaker:decision"},
    $| {"id":"b","type":"snaker:task"},
    $| {"id":"c","type":"snaker:task"}
    $| ],"edges":[
    $| {"id":"e1","sourceNodeId":"a","targetNodeId":"route"},
    $| {"id":"e2","sourceNodeId":"route","targetNodeId":"b"},
    $| {"id":"e3","sourceNodeId":"route","targetNodeId":"c"},
    $| {"id":"e4","sourceNodeId":"c","targetNodeId":"route"}
    $| ]}
  let model = @parser.parse_model(content)
  let next = model.get_next_task_models("a")
  assert_eq(next.length(), 2)
  assert_eq(next[0].id, "b")
  assert_eq(next[1].id, "c")
}
