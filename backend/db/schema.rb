# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_02_000000) do
  create_table "employees", force: :cascade do |t|
    t.string "full_name", null: false
    t.string "email", null: false
    t.string "job_title", null: false
    t.string "department", null: false
    t.string "country", null: false
    t.string "currency", limit: 3, null: false
    t.integer "annual_salary", null: false
    t.string "seniority", null: false
    t.date "hire_date", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active", "country", "job_title"], name: "index_employees_on_active_and_country_and_job_title"
    t.index ["active", "country"], name: "index_employees_on_active_and_country"
    t.index ["active", "department"], name: "index_employees_on_active_and_department"
    t.index ["active", "full_name", "id"], name: "index_employees_on_active_and_full_name_and_id"
    t.index ["active", "seniority"], name: "index_employees_on_active_and_seniority"
    t.index ["email"], name: "index_employees_on_email", unique: true
    t.index ["full_name"], name: "index_employees_on_full_name"
  end
end
