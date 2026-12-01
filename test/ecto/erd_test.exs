defmodule Ecto.ERDTest.IncompleteSchema do
  def __schema__(:query), do: :query
end

defmodule Ecto.ERDTest do
  use ExUnit.Case
  import ExUnit.CaptureLog
  alias Ecto.ERD.{Node, Field, Graph, Edge, Render, SchemaModules}
  alias Ecto.ERD.Document.{D2, DBML, Dot, Mermaid, PlantUML, QuickDBD}

  setup_all do
    Enum.each(Ecto.ERD.Example.schemas(), &Code.ensure_loaded!/1)
    :ok
  end

  test "skips modules that implement only part of the Ecto schema API" do
    refute SchemaModules.ecto_schema?(Ecto.ERDTest.IncompleteSchema)

    log =
      capture_log(fn ->
        assert Graph.new([Ecto.ERDTest.IncompleteSchema], [:associations, :embeds]) == %Graph{
                 nodes: [],
                 edges: []
               }
      end)

    assert log =~ "does not implement the Ecto schema API"
  end

  defp enum_field(values) do
    Field.new(%{
      name: :status,
      type: {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: values)}}
    })
  end

  defp enum_graph(values) do
    %Graph{
      nodes: [
        %Node{source: "users", schema_module: MyApp.User, fields: [enum_field(values)]}
      ],
      edges: []
    }
  end

  test inspect(&DBML.enums_mapping/1) do
    result =
      [
        %Node{
          source: "credentials",
          fields: [
            Field.new(%{
              name: :flow,
              type: {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: [:simple, :complex])}}
            })
          ]
        },
        %Node{
          source: "invitations",
          fields: [
            Field.new(%{
              name: :flow,
              type: {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: [:simple, :complex])}}
            })
          ]
        },
        %Node{
          source: "users",
          fields: [
            Field.new(%{
              name: :status,
              type:
                {:parameterized,
                 {Ecto.Enum, Ecto.Enum.init(values: [:active, :suspended, :invited])}}
            })
          ]
        },
        %Node{
          source: "admins",
          fields: [
            Field.new(%{
              name: :status,
              type: {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: [:active, :suspended])}}
            })
          ]
        },
        %Node{
          source: "projects",
          fields: [
            Field.new(%{
              name: :status,
              type: {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: [:live, :closed])}}
            })
          ]
        }
      ]
      |> DBML.enums_mapping()

    assert result == %{
             ["admins", :status] => {"admins_status", ["active", "suspended"]},
             ["credentials", :flow] => {"flow", ["complex", "simple"]},
             ["invitations", :flow] => {"flow", ["complex", "simple"]},
             ["projects", :status] => {"projects_status", ["closed", "live"]},
             ["users", :status] => {"users_status", ["active", "invited", "suspended"]}
           }
  end

  test "DOT format renders primary key indicator" do
    graph = %Graph{
      nodes: [
        %Node{
          source: "users",
          schema_module: MyApp.User,
          fields: [
            Field.new(%{name: :id, type: :integer, primary?: true}),
            Field.new(%{name: :email, type: :string, primary?: false}),
            Field.new(%{name: :name, type: :string, primary?: false})
          ]
        }
      ],
      edges: []
    }

    result = Dot.render(graph, [])

    # Verify that the primary key field is bold
    assert result =~ ~r/<b>:id\s*<\/b>/
    # Verify that non-primary fields are not bold
    refute result =~ ~r/<b>:email\s*<\/b>/
    refute result =~ ~r/<b>:name\s*<\/b>/
  end

  describe "enum_values_order option" do
    test "DOT defaults to :asc" do
      assert Dot.render(enum_graph([:b, :a, :c]), []) =~ "#Enum&lt;[:a, :b, :c]&gt;"
    end

    test "DOT respects :desc" do
      assert Dot.render(enum_graph([:b, :a, :c]), enum_values_order: :desc) =~
               "#Enum&lt;[:c, :b, :a]&gt;"
    end

    test "D2 defaults to :asc" do
      assert D2.render(enum_graph([:b, :a, :c]), []) =~ ~s("#Enum<[:a, :b, :c]>")
    end

    test "D2 respects :desc" do
      assert D2.render(enum_graph([:b, :a, :c]), enum_values_order: :desc) =~
               ~s("#Enum<[:c, :b, :a]>")
    end

    test "PlantUML preserves on_dump order by default" do
      values = [:b, :a, :c]
      %{on_dump: on_dump} = Ecto.Enum.init(values: values)
      expected = "enum(#{Enum.join(Map.values(on_dump), ",")})"
      assert PlantUML.render(enum_graph(values), []) =~ expected
    end

    test "PlantUML respects :asc" do
      assert PlantUML.render(enum_graph([:b, :a, :c]), enum_values_order: :asc) =~ "enum(a,b,c)"
    end

    test "PlantUML respects :desc" do
      assert PlantUML.render(enum_graph([:b, :a, :c]), enum_values_order: :desc) =~ "enum(c,b,a)"
    end

    test "QuickDBD preserves on_dump order by default" do
      values = [:b, :a, :c]
      %{on_dump: on_dump} = Ecto.Enum.init(values: values)
      expected = "enum(#{Enum.join(Map.values(on_dump), ",")})"
      assert QuickDBD.render(enum_graph(values), []) =~ expected
    end

    test "QuickDBD respects :asc" do
      assert QuickDBD.render(enum_graph([:b, :a, :c]), enum_values_order: :asc) =~ "enum(a,b,c)"
    end
  end

  describe "enum_values_limit option" do
    @values_11 Enum.map(1..11, &:"v#{&1}")

    test "DOT truncates at 10 by default with `...` suffix" do
      result = Dot.render(enum_graph(@values_11), [])
      assert result =~ "..."
      refute result =~ ":v9,"
    end

    test "DOT lists everything with :infinity" do
      result = Dot.render(enum_graph(@values_11), enum_values_limit: :infinity)
      refute result =~ "..."
      assert result =~ ":v11"
      assert result =~ ":v9"
    end

    test "DOT honors a custom integer limit" do
      result = Dot.render(enum_graph([:a, :b, :c, :d]), enum_values_limit: 2)
      assert result =~ "#Enum&lt;[:a, :b, ...]&gt;"
    end

    test "DOT does not append `...` when limit equals length" do
      result = Dot.render(enum_graph([:a, :b, :c]), enum_values_limit: 3)
      refute result =~ "..."
      assert result =~ "#Enum&lt;[:a, :b, :c]&gt;"
    end

    test "D2 truncates at 10 by default with `...` suffix" do
      result = D2.render(enum_graph(@values_11), [])
      assert result =~ "..."
      refute result =~ ":v9,"
    end

    test "D2 lists everything with :infinity" do
      result = D2.render(enum_graph(@values_11), enum_values_limit: :infinity)
      refute result =~ "..."
      assert result =~ ":v11"
      assert result =~ ":v9"
    end

    test "D2 honors a custom integer limit" do
      result = D2.render(enum_graph([:a, :b, :c, :d]), enum_values_limit: 2)
      assert result =~ ~s("#Enum<[:a, :b, ...]>")
    end

    test "D2 does not append `...` when limit equals length" do
      result = D2.render(enum_graph([:a, :b, :c]), enum_values_limit: 3)
      refute result =~ "..."
      assert result =~ ~s("#Enum<[:a, :b, :c]>")
    end

    test "PlantUML truncates at 10 by default" do
      assert PlantUML.render(enum_graph(@values_11), []) =~
               "enum(v1,v2,v3,v4,v5,v6,v7,v8,v9,v10,...)"
    end

    test "PlantUML lists everything with :infinity" do
      assert PlantUML.render(enum_graph(@values_11), enum_values_limit: :infinity) =~
               "enum(v1,v2,v3,v4,v5,v6,v7,v8,v9,v10,v11)"
    end

    test "PlantUML honors a custom integer limit" do
      result = PlantUML.render(enum_graph([:a, :b, :c, :d]), enum_values_limit: 2)
      assert result =~ ~r/enum\(\w+,\w+,\.\.\.\)/
    end

    test "QuickDBD lists everything by default" do
      assert QuickDBD.render(enum_graph(@values_11), []) =~
               "enum(v1,v2,v3,v4,v5,v6,v7,v8,v9,v10,v11)"
    end

    test "QuickDBD honors a custom integer limit" do
      result = QuickDBD.render(enum_graph([:a, :b, :c, :d]), enum_values_limit: 2)
      assert result =~ ~r/enum\(\w+,\w+,\.\.\.\)/
    end

    test "DBML lists everything by default" do
      result = DBML.render(enum_graph(@values_11), [])

      Enum.each(@values_11, fn value ->
        assert result =~ to_string(value)
      end)

      refute result =~ "..."
    end

    test "DBML honors a custom integer limit and appends `...`" do
      result = DBML.render(enum_graph([:a, :b, :c, :d]), enum_values_limit: 2)
      assert result =~ "..."
    end
  end

  describe "D2 format" do
    test "renders a schema as a quoted sql_table with left-to-right direction" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :email, type: :string, primary?: false})
            ]
          }
        ],
        edges: []
      }

      result = D2.render(graph, [])

      assert result =~ "direction: right"
      assert result =~ ~s("MyApp.User": {)
      assert result =~ "shape: sql_table"
      assert result =~ ~s(":id": ":integer")
      assert result =~ ~s(":email": ":string")
    end

    test "configures the ELK layout engine so crow's-foot arrowheads sit flush" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      assert D2.render(graph, []) =~ "layout-engine: elk"
    end

    test "marks a primary key field with a primary_key constraint" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :email, type: :string, primary?: false})
            ]
          }
        ],
        edges: []
      }

      result = D2.render(graph, [])

      assert result =~ ~s(":id": ":integer" {constraint: primary_key})
      refute result =~ ~s(":email": ":string" {constraint)
    end

    test "pads the type with a trailing space when it equals the field name" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :id, primary?: true})]
          }
        ],
        edges: []
      }

      # without the pad, d2 suppresses the value and blanks the type cell
      assert D2.render(graph, []) =~ ~s(":id": ":id " {constraint: primary_key})
    end

    test "does not pad a type that differs from the field name" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :email, type: :string})]
          }
        ],
        edges: []
      }

      assert D2.render(graph, []) =~ ~s(":email": ":string"\n)
    end

    test "pads on a case-only match because d2 keys fold case" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :ID, type: :id})]
          }
        ],
        edges: []
      }

      assert D2.render(graph, []) =~ ~s(":ID": ":id ")
    end

    test "renders array types Elixir-style, recursing into the element type" do
      enum_type = {:parameterized, {Ecto.Enum, Ecto.Enum.init(values: [:a, :b])}}

      graph = %Graph{
        nodes: [
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [Field.new(%{name: :tags, type: {:array, enum_type}})]
          }
        ],
        edges: []
      }

      assert D2.render(graph, []) =~ ~s(":tags": "{:array, #Enum<[:a, :b]>}")
    end

    test "renders a has_many edge as crow's-foot between field ports" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :user_id, type: :integer})
            ]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :user_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~ ~s("MyApp.User".":id" <-> "MyApp.Post".":user_id")
      assert result =~ "source-arrowhead.shape: cf-one-required"
      assert result =~ "target-arrowhead.shape: cf-many-required"
    end

    test "renders a has_one edge with a cf-one target arrowhead" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "avatars",
            schema_module: MyApp.Avatar,
            fields: [Field.new(%{name: :user_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"avatars", MyApp.Avatar, {:field, :user_id}},
            assoc_types: [has: :one]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~ "source-arrowhead.shape: cf-one-required"
      assert result =~ "target-arrowhead.shape: cf-one\n"
      refute result =~ "cf-many"
    end

    test "marks an edge-target field with a foreign_key constraint" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :user_id, type: :integer})
            ]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :user_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      assert D2.render(graph, []) =~ ~s(":user_id": ":integer" {constraint: foreign_key})
    end

    test "marks a field that is both primary and foreign with both constraints" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "user_settings",
            schema_module: MyApp.UserSettings,
            fields: [Field.new(%{name: :user_id, type: :integer, primary?: true})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"user_settings", MyApp.UserSettings, {:field, :user_id}},
            assoc_types: [has: :one]
          }
        ]
      }

      assert D2.render(graph, []) =~
               ~s(":user_id": ":integer" {constraint: [primary_key; foreign_key]})
    end

    test "places clustered nodes in a colored container and qualifies edge endpoints" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [Field.new(%{name: :user_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :user_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~ ~s("cluster_Accounts": {)
      assert result =~ ~s(label: "Accounts")
      assert result =~ ~s(style.fill: "#{Ecto.ERD.Color.get("Accounts")}")
      assert result =~ ~s("cluster_Accounts"."MyApp.User": {)
      assert result =~ ~s("cluster_Accounts"."MyApp.User".":id" <-> "MyApp.Post".":user_id")
    end

    test "a global node named like a cluster does not collide with the container key" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "accounts",
            schema_module: Accounts,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      result = D2.render(graph, [])

      # container key is prefixed, so the global "Accounts" sql_table keeps its key
      assert result =~ ~s("cluster_Accounts": {)
      assert result =~ ~s("Accounts": {\n  shape: sql_table)
    end

    test "case-only global node ids keep distinct keys, labels, and edge endpoints" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "User",
            schema_module: nil,
            fields: [Field.new(%{name: :upper_id, type: :integer, primary?: true})]
          },
          %Node{
            source: "user",
            schema_module: nil,
            fields: [Field.new(%{name: :lower_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"User", nil, {:field, :upper_id}},
            to: {"user", nil, {:field, :lower_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      rich = D2.render(graph, [])

      assert rich =~ ~s("User": {\n  shape: sql_table)
      assert rich =~ ~s("node_user": {\n  shape: sql_table\n  label: "user")
      assert rich =~ ~s("User".":upper_id" <-> "node_user".":lower_id")

      bare = D2.render(graph, columns: [])

      assert bare =~ ~s(\n\n"User"\n\n)
      assert bare =~ ~s(\n\n"node_user": "user"\n\n)
      assert bare =~ ~s("User" <-> "node_user": {)
    end

    test "case-only cluster names keep distinct containers and edge endpoints" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "A",
            schema_module: nil,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "B",
            schema_module: nil,
            cluster: "accounts",
            fields: [Field.new(%{name: :a_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"A", nil, {:field, :id}},
            to: {"B", nil, {:field, :a_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~ ~s("cluster_Accounts": {\n  label: "Accounts")
      assert result =~ ~s("cluster_cluster_accounts": {\n  label: "accounts")

      assert result =~
               ~s("cluster_Accounts"."A".":id" <-> "cluster_cluster_accounts"."B".":a_id")
    end

    test "escalates the prefix when a global node is named like the container key" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "cluster_Accounts",
            schema_module: nil,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      result = D2.render(graph, [])

      assert result =~ ~s("cluster_cluster_Accounts": {)
      assert result =~ ~s(label: "Accounts")
      assert result =~ ~s("cluster_Accounts": {\n  shape: sql_table)
    end

    test "escalates on a case-only container-key collision" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "CLUSTER_ACCOUNTS",
            schema_module: nil,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      result = D2.render(graph, [])

      # d2 keys are case-insensitive, so a case-only match still merges
      assert result =~ ~s("cluster_cluster_Accounts": {)
      assert result =~ ~s("CLUSTER_ACCOUNTS": {\n  shape: sql_table)
    end

    test "edge endpoints use the escalated container key" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "cluster_Accounts",
            schema_module: nil,
            fields: [Field.new(%{name: :user_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"cluster_Accounts", nil, {:field, :user_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~
               ~s("cluster_cluster_Accounts"."MyApp.User".":id" <-> "cluster_Accounts".":user_id")
    end

    test "keeps escalating while the longer prefix still collides" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "cluster_Accounts",
            schema_module: nil,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "cluster_cluster_Accounts",
            schema_module: nil,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      assert D2.render(graph, []) =~ ~s("cluster_cluster_cluster_Accounts": {)
    end

    test "columns: [] keeps a colliding global node distinct from the container" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            cluster: "Accounts",
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "cluster_Accounts",
            schema_module: nil,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      result = D2.render(graph, columns: [])

      # bare node statement and container must not silently merge
      assert result =~ ~s(\n\n"cluster_Accounts"\n\n)
      assert result =~ ~s("cluster_cluster_Accounts": {)
    end

    test "columns: [] renders bare nodes and node-level edges" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [Field.new(%{name: :user_id, type: :integer})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :user_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      result = D2.render(graph, columns: [])

      refute result =~ "shape: sql_table"
      refute result =~ ":id"
      assert result =~ ~s("MyApp.User" <-> "MyApp.Post": {)
      assert result =~ "target-arrowhead.shape: cf-many-required"
    end

    test "columns: [] dedups multiple edges between the same node pair" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          },
          %Node{
            source: "posts",
            schema_module: MyApp.Post,
            fields: [
              Field.new(%{name: :author_id, type: :integer}),
              Field.new(%{name: :editor_id, type: :integer})
            ]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :author_id}},
            assoc_types: [has: :many]
          },
          %Edge{
            from: {"users", MyApp.User, {:field, :id}},
            to: {"posts", MyApp.Post, {:field, :editor_id}},
            assoc_types: [has: :many]
          }
        ]
      }

      bare = D2.render(graph, columns: [])
      # split yields occurrences + 1 parts, so 2 parts == exactly one edge
      assert bare |> String.split(~s("MyApp.User" <-> "MyApp.Post")) |> length() == 2

      rich = D2.render(graph, [])
      assert rich =~ ~s("MyApp.User".":id" <-> "MyApp.Post".":author_id")
      assert rich =~ ~s("MyApp.User".":id" <-> "MyApp.Post".":editor_id")
    end

    test "raises a clear error for unsupported column subsets" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :id, type: :integer, primary?: true})]
          }
        ],
        edges: []
      }

      assert_raise RuntimeError, ~r/only the default \[:name, :type\] columns or \[\]/, fn ->
        D2.render(graph, columns: [:name])
      end
    end

    test "escapes backslashes before quotes in D2 strings" do
      graph = %Graph{
        nodes: [
          %Node{source: ~S(back\slash), schema_module: nil, fields: []},
          %Node{source: ~S(precede\"), schema_module: nil, fields: []}
        ],
        edges: []
      }

      result = D2.render(graph, [])

      assert result =~ ~S("back\\slash")
      assert result =~ ~S("precede\\\"")
    end

    test "escapes ${ to prevent d2 variable substitution" do
      graph = %Graph{
        nodes: [%Node{source: "dollar${var}", schema_module: nil, fields: []}],
        edges: []
      }

      assert D2.render(graph, []) =~ ~S("dollar\${var}")
    end

    test "escapes a bare $ to prevent d2 variable substitution" do
      graph = %Graph{
        nodes: [%Node{source: "dollar_amount$", schema_module: nil, fields: []}],
        edges: []
      }

      result = D2.render(graph, []) |> IO.iodata_to_binary()

      assert result =~ ~S("dollar_amount\$")
      refute result =~ ~r/[^\\]\$/
    end

    test "escapes a bare $ carried by a parameterized type" do
      type = {:parameterized, {SomeMod.Pattern, %{pattern: "^[A-Z]{2}$"}}}

      graph = %Graph{
        nodes: [
          %Node{
            source: "things",
            schema_module: MyApp.Thing,
            fields: [Field.new(%{name: :code, type: type})]
          }
        ],
        edges: []
      }

      result = D2.render(graph, []) |> IO.iodata_to_binary()

      assert result =~ ~S(^[A-Z]{2}\$)
      refute result =~ ~r/[^\\]\$/
    end

    test "escapes raw newlines so the document still parses" do
      graph = %Graph{
        nodes: [%Node{source: "new\nline", schema_module: nil, fields: []}],
        edges: []
      }

      assert D2.render(graph, []) =~ ~S("new\nline")
    end

    test "renders an embedded schema as a header-port edge with an Elixir-style type" do
      embed_type =
        {:parameterized,
         {Ecto.Embedded, %Ecto.Embedded{cardinality: :one, related: MyApp.Profile}}}

      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :profile, type: embed_type})
            ]
          },
          %Node{
            source: nil,
            schema_module: MyApp.Profile,
            fields: [Field.new(%{name: :name, type: :string})]
          }
        ],
        edges: [
          %Edge{
            from: {"users", MyApp.User, {:field, :profile}},
            to: {nil, MyApp.Profile, {:header, :schema_module}},
            assoc_types: [has: :one]
          }
        ]
      }

      result = D2.render(graph, [])

      assert result =~ ~s(":profile": "#Ecto.Embedded<[one: MyApp.Profile]>")
      assert result =~ ~s("MyApp.User".":profile" <-> "MyApp.Profile": {)
      refute result =~ ~s(<-> "MyApp.Profile".")
    end
  end

  describe "map_node type overrides and parameterized fallback" do
    defp one_field_graph(type) do
      %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :code, type: type})]
          }
        ],
        edges: []
      }
    end

    defp iso_code_type do
      {:parameterized,
       {Ecto.ERD.Example.Type.IsoCode, Ecto.ERD.Example.Type.IsoCode.init(pattern: "^[A-Z]{3}$")}}
    end

    defp money_type(opts) do
      {:parameterized, {Ecto.ERD.Example.Type.Money, Ecto.ERD.Example.Type.Money.init(opts)}}
    end

    test "Render.sql_type/1 returns a binary override verbatim" do
      assert Render.sql_type("citext") == "citext"
    end

    test "Render.sql_type/1 still maps reflected base types" do
      assert Render.sql_type(:string) == "varchar"
      assert Render.sql_type(:map) == "jsonb"
    end

    test "Render.elixir_type/2 returns a binary override verbatim" do
      assert Render.elixir_type("citext", []) == "citext"
    end

    test "Render.elixir_type/2 falls back to Ecto.Type.format/1 for parameterized types" do
      result = Render.elixir_type(iso_code_type(), [])
      assert result == Ecto.Type.format(iso_code_type())
      assert result =~ "#Ecto.ERD.Example.Type.IsoCode<"
    end

    test "Render.elixir_type/2 honors a type's own format/1 callback" do
      result = Render.elixir_type(money_type(currency: "EUR"), [])
      assert result == "Money(EUR)"
      refute result =~ ~r/^#\w.*</
    end

    test "a type with format/1 renders its domain label in D2/Dot, not #Module<params>" do
      graph = one_field_graph(money_type(currency: "JPY"))

      d2 = D2.render(graph, []) |> IO.iodata_to_binary()
      assert d2 =~ ~s|":code": "Money(JPY)"|
      refute d2 =~ "#Ecto.ERD.Example.Type.Money<"
      refute d2 =~ "currency:"

      dot = Dot.render(graph, []) |> IO.iodata_to_binary()
      assert dot =~ "Money(JPY)"
      refute dot =~ "#Ecto.ERD.Example.Type.Money&lt;"
    end

    test "binary override renders in every table format without crashing" do
      graph = one_field_graph("citext")

      assert DBML.render(graph, []) |> IO.iodata_to_binary() =~ "citext"
      assert QuickDBD.render(graph, []) |> IO.iodata_to_binary() =~ "citext"
      assert Mermaid.render(graph, []) |> IO.iodata_to_binary() =~ "citext"
      assert PlantUML.render(graph, []) |> IO.iodata_to_binary() =~ "citext"
    end

    test "binary override renders in the Elixir-flavored formats" do
      graph = one_field_graph("citext")

      assert D2.render(graph, []) |> IO.iodata_to_binary() =~ ~s(":code": "citext")
      assert Dot.render(graph, []) |> IO.iodata_to_binary() =~ "citext"
    end

    test "parameterized type without format/1 renders via fallback in D2/Dot" do
      graph = one_field_graph(iso_code_type())

      d2 = D2.render(graph, []) |> IO.iodata_to_binary()
      assert d2 =~ "#Ecto.ERD.Example.Type.IsoCode<"
      refute d2 =~ "{:parameterized,"

      dot = Dot.render(graph, []) |> IO.iodata_to_binary()
      assert dot =~ "#Ecto.ERD.Example.Type.IsoCode&lt;"
      refute dot =~ "{:parameterized,"
    end

    test "map_node returning a binary type flows through Document.render/4 in every format" do
      rewrite = fn
        %Node{schema_module: Ecto.ERD.Example.Accounts.User} = node ->
          update_in(node.fields, fn fields ->
            Enum.map(fields, fn
              %Field{name: :email} = f -> %{f | type: "citext"}
              f -> f
            end)
          end)

        node ->
          node
      end

      for ext <- ~w(.dot .d2 .dbml .mmd .puml .qdbd) do
        output =
          Ecto.ERD.Document.render(Ecto.ERD.Example.schemas(), ext, rewrite, [])
          |> IO.iodata_to_binary()

        assert output =~ "citext", "expected citext in #{ext} output"
      end
    end
  end

  describe "binary type override escaping" do
    defp coded_graph(type) do
      %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :code, type: type})]
          }
        ],
        edges: []
      }
    end

    # --- DBML: types must flow through Render.in_quotes like names/enums do ---

    test "DBML quotes a binary type containing whitespace" do
      result = DBML.render(coded_graph("character varying"), []) |> IO.iodata_to_binary()
      assert result =~ ~s(code "character varying")
    end

    test "DBML escapes an embedded quote in a binary type" do
      result = DBML.render(coded_graph(~S(ev"il)), []) |> IO.iodata_to_binary()
      # Render.in_quotes backslash-escapes the inner quote inside the quoted value
      assert result =~ ~S("ev\"il")
      # the raw unescaped form must not leak into the field row
      refute result =~ ~s(code ev"il)
    end

    test "DBML leaves a safe binary type unquoted" do
      result = DBML.render(coded_graph("citext"), []) |> IO.iodata_to_binary()
      assert result =~ ~s(code citext)
      refute result =~ ~s("citext")
    end

    # --- PlantUML: binary type overrides are emitted verbatim (bare strings) ---

    test "PlantUML emits a binary type containing whitespace verbatim" do
      result = PlantUML.render(coded_graph("character varying"), []) |> IO.iodata_to_binary()
      assert result =~ ~s(: character varying)
      refute result =~ ~s("character varying")
    end

    test "PlantUML emits a binary type containing a brace verbatim" do
      result = PlantUML.render(coded_graph("ev}il"), []) |> IO.iodata_to_binary()
      assert result =~ ~s(: ev}il)
      refute result =~ ~s("ev}il")
    end

    test "PlantUML emits a binary type containing a quote verbatim" do
      result = PlantUML.render(coded_graph(~S(ev"il)), []) |> IO.iodata_to_binary()
      assert result =~ ~S(: ev"il)
      refute result =~ ~S("ev\"il")
    end

    test "PlantUML leaves a safe binary type unquoted" do
      result = PlantUML.render(coded_graph("citext"), []) |> IO.iodata_to_binary()
      assert result =~ ~r/:\s+citext/
      refute result =~ ~s("citext")
    end

    # --- Mermaid: no quoting mechanism; warn and drop invalid-type fields ---
    # Valid Mermaid type grammar: ^[A-Za-z][A-Za-z0-9_\-()\[\]]*\??$

    test "Mermaid renders a type with parentheses and brackets" do
      result = Mermaid.render(coded_graph("numeric(10)"), []) |> IO.iodata_to_binary()
      assert result =~ "numeric(10) code"
    end

    test "Mermaid warns and drops a type containing a comma" do
      log =
        capture_log(fn ->
          result = Mermaid.render(coded_graph("numeric(10,2)"), []) |> IO.iodata_to_binary()
          refute result =~ "numeric(10,2)"
          refute result =~ "code"
        end)

      assert log =~ "code"
    end

    test "Mermaid warns and drops an optional (nullable) type ending in ?" do
      log =
        capture_log(fn ->
          result = Mermaid.render(coded_graph("varchar?"), []) |> IO.iodata_to_binary()
          refute result =~ "varchar?"
          refute result =~ "code"
        end)

      assert log =~ "code"
    end

    test "Mermaid warns and drops a field whose type contains whitespace" do
      log =
        capture_log(fn ->
          result = Mermaid.render(coded_graph("character varying"), []) |> IO.iodata_to_binary()
          refute result =~ "character varying"
          refute result =~ "code"
        end)

      assert log =~ "code"
    end

    test "Mermaid warns and drops a field whose type does not start alphabetic" do
      log =
        capture_log(fn ->
          result = Mermaid.render(coded_graph("1up"), []) |> IO.iodata_to_binary()
          refute result =~ "1up"
          refute result =~ "code"
        end)

      assert log =~ "code"
    end

    test "Mermaid warns and drops a field whose type carries a newline" do
      log =
        capture_log(fn ->
          result = Mermaid.render(coded_graph("ev\nil"), []) |> IO.iodata_to_binary()
          refute result =~ "ev\nil"
          refute result =~ "code"
        end)

      assert log =~ "code"
    end

    test "Mermaid rejects a trailing newline in a type, field name, or source" do
      for graph <- [
            coded_graph("citext\n"),
            put_in(coded_graph("citext").nodes, [
              %Node{source: "users", fields: [Field.new(%{name: :"code\n", type: :string})]}
            ]),
            put_in(coded_graph("citext").nodes, [
              %Node{source: "users\n", fields: []}
            ])
          ] do
        log =
          capture_log(fn ->
            result = Mermaid.render(graph, []) |> IO.iodata_to_binary()
            refute result =~ "code"
            refute result =~ "users\n {"
          end)

        assert log =~ "invalid symbols"
      end
    end

    test "Mermaid keeps a valid field when a sibling field has an invalid type" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [
              Field.new(%{name: :id, type: :integer, primary?: true}),
              Field.new(%{name: :bad, type: "character varying"})
            ]
          }
        ],
        edges: []
      }

      log =
        capture_log(fn ->
          result = Mermaid.render(graph, []) |> IO.iodata_to_binary()
          assert result =~ "integer id"
          refute result =~ "bad"
        end)

      assert log =~ "bad"
    end

    test "Mermaid allows a leading underscore in both type and name" do
      graph = %Graph{
        nodes: [
          %Node{
            source: "users",
            schema_module: MyApp.User,
            fields: [Field.new(%{name: :_legacy, type: "_legacy"})]
          }
        ],
        edges: []
      }

      log =
        capture_log(fn ->
          result = Mermaid.render(graph, []) |> IO.iodata_to_binary()
          assert result =~ "_legacy _legacy"
        end)

      refute log =~ "invalid symbols"
    end
  end
end
